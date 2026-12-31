"""UPower events drive one escalating desktop warning per discharge."""
import argparse
import asyncio
from dataclasses import dataclass
import json
from pathlib import Path
import signal
import uuid


@dataclass(frozen=True)
class PowerSnapshot:
    has_battery: bool
    on_battery: bool
    percentage: float

    @classmethod
    def decode(cls, value):
        return cls(value['has_battery'], value['on_battery'], value['percentage'])


def event(kind, **fields):
    print(json.dumps({'event': kind, **fields}), flush=True)


def warning_levels(configuration, user_levels):
    defaults = [configuration['unplugged'], *configuration['levels']]
    if user_levels is None:
        return defaults
    try:
        own = json.loads(user_levels.read_text())
    except FileNotFoundError:
        return defaults
    unplugged = {**defaults[0], 'dismissal': own['unplugged']}
    levels = [{**base, 'percentage': row['percentage'], 'dismissal': row['dismissal']}
              for base, row in zip(defaults[1:], own['levels'], strict=True)]
    if any(row['dismissal'] not in ('Fading', 'Clicked') for row in [unplugged, *levels]):
        raise ValueError('dismissal must be Fading or Clicked')
    limits = [row['percentage'] for row in levels]
    if any(type(x) is not int or not 0 <= x <= 100 for x in limits) or not all(
            a > b for a, b in zip(limits, limits[1:])):
        raise ValueError('battery percentages must be descending integers from 0 to 100')
    return [unplugged, *levels]


class Controller:
    def __init__(self, notifier, configuration, user_levels=None):
        self.notifier = notifier
        self.configuration = configuration
        self.user_levels = user_levels
        self.level = None
        self.notice = None

    async def update(self, snapshot):
        if not snapshot.has_battery or not snapshot.on_battery:
            self.level = None
            return await self.withdraw()
        levels = warning_levels(self.configuration, self.user_levels)
        reached = max(index for index, level in enumerate(levels)
                      if index == 0 or snapshot.percentage <= level['percentage'])
        if self.level is not None and reached <= self.level:
            return 'unchanged'
        if self.notifier.owner is None:
            return 'unchanged'
        level = levels[reached]
        presentation = self.configuration['presentations'][level['presentation']]
        fields = {'percentage': snapshot.percentage}
        timeout = 0 if level['dismissal'] == 'Clicked' else self.configuration['fading_ms']
        notice = await self.notifier.post(
            level['summary'].format(**fields), level['body'].format(**fields),
            presentation, timeout, self.notice)
        if notice is None:
            return 'unchanged'
        self.notice = notice
        self.level = reached
        event('posted', owner=notice.owner, identifier=notice.identifier, level=reached)
        return 'posted'

    async def withdraw(self):
        if self.notice is None:
            return 'unchanged'
        notice = self.notice
        closed = await self.notifier.close(notice)
        self.notice = None
        if closed:
            event('withdrawn', owner=notice.owner, identifier=notice.identifier, reason='CloseNotification')
            return 'withdrawn'
        return 'unchanged'

    def server_replaced(self):
        # IDs belong to a particular bus owner, not the replacement server.
        self.notice = None


@dataclass
class Notice:
    owner: str
    identifier: int
    closed: asyncio.Future


class SessionNotifier:
    def __init__(self, configuration, changed):
        self.configuration = configuration
        self.changed = changed
        self.bus = None
        self.owner = None
        self.proxy = None
        self.notices = {}

    async def connect(self):
        from dbus_next.aio import MessageBus
        self.bus = await MessageBus().connect()
        description = await self.bus.introspect('org.freedesktop.DBus', '/org/freedesktop/DBus')
        self.database = self.bus.get_proxy_object('org.freedesktop.DBus', '/org/freedesktop/DBus', description).get_interface('org.freedesktop.DBus')
        self.database.on_name_owner_changed(self.owner_changed)
        await self.bind()

    async def bind(self):
        from dbus_next.errors import DBusError
        try:
            owner = await self.database.call_get_name_owner('org.freedesktop.Notifications')
            description = await self.bus.introspect(owner, '/org/freedesktop/Notifications')
        except DBusError as exc:
            if exc.type in ('org.freedesktop.DBus.Error.NameHasNoOwner',
                            'org.freedesktop.DBus.Error.ServiceUnknown'):
                return
            raise
        proxy = self.bus.get_proxy_object(owner, '/org/freedesktop/Notifications', description).get_interface('org.freedesktop.Notifications')
        proxy.on_notification_closed(lambda identifier, reason: self.closed(owner, identifier, reason))
        self.owner, self.proxy = owner, proxy

    def owner_changed(self, name, previous, current):
        if name == 'org.freedesktop.Notifications' and previous == self.owner:
            for notice in self.notices.values():
                if not notice.closed.done():
                    notice.closed.set_result('server-gone')
            self.notices.clear()
            self.owner = None
        if name == 'org.freedesktop.Notifications' and current:
            self.changed('server')

    def closed(self, owner, identifier, reason):
        notice = self.notices.pop((owner, identifier), None)
        if notice is not None and not notice.closed.done():
            notice.closed.set_result(reason)

    async def post(self, summary, body, presentation, timeout, previous):
        from dbus_next import Variant
        if self.owner is None:
            return None
        replacement = previous.identifier if previous is not None and previous.owner == self.owner and not previous.closed.done() else 0
        identifier = await self.proxy.call_notify(self.configuration['app_name'], replacement,
            presentation['icon'], summary, body, [],
            {'urgency': Variant('y', presentation['urgency']),
             'category': Variant('s', presentation['category'])}, timeout)
        if replacement == identifier and previous is not None:
            return previous
        notice = Notice(self.owner, identifier, asyncio.get_running_loop().create_future())
        self.notices[(notice.owner, identifier)] = notice
        return notice

    async def close(self, notice):
        if notice.closed.done():
            return False
        if notice.owner != self.owner:
            # The old server has gone; never send its ID to another owner.
            return False
        await self.proxy.call_close_notification(notice.identifier)
        reason = await asyncio.wait_for(asyncio.shield(notice.closed), self.configuration['close_timeout_seconds'])
        if reason != 3:
            raise RuntimeError('notification withdrawal was not acknowledged')
        return True

    def disconnect(self):
        if self.bus is not None:
            self.bus.disconnect()


class PowerSource:
    def __init__(self, changed):
        self.changed = changed
        self.bus = None

    async def connect(self):
        from dbus_next import BusType
        from dbus_next.aio import MessageBus
        self.bus = await MessageBus(bus_type=BusType.SYSTEM).connect()
        description = await self.bus.introspect('org.freedesktop.UPower', '/org/freedesktop/UPower')
        root = self.bus.get_proxy_object('org.freedesktop.UPower', '/org/freedesktop/UPower', description)
        self.root = root.get_interface('org.freedesktop.DBus.Properties')
        self.root.on_properties_changed(self.properties_changed)
        path = await root.get_interface('org.freedesktop.UPower').call_get_display_device()
        description = await self.bus.introspect('org.freedesktop.UPower', path)
        self.device = self.bus.get_proxy_object('org.freedesktop.UPower', path, description).get_interface('org.freedesktop.DBus.Properties')
        self.device.on_properties_changed(self.properties_changed)

        login_name = 'org.freedesktop.login1'
        login_path = '/org/freedesktop/login1'
        description = await self.bus.introspect(login_name, login_path)
        login = self.bus.get_proxy_object(login_name, login_path, description)
        login.get_interface('org.freedesktop.login1.Manager').on_prepare_for_sleep(
            self.prepare_for_sleep)

    def prepare_for_sleep(self, entering):
        if not entering:
            self.changed('wake')

    def properties_changed(self, interface, changed, invalidated):
        keys = ({'OnBattery'} if interface == 'org.freedesktop.UPower'
                else {'Type', 'IsPresent', 'Percentage'})
        if keys.intersection(changed) or keys.intersection(invalidated):
            self.changed('power')

    async def snapshot(self):
        root = await self.root.call_get_all('org.freedesktop.UPower')
        device = await self.device.call_get_all('org.freedesktop.UPower.Device')
        # Type 2 is the UPower DeviceType wire value for a system battery.
        present = device['Type'].value == 2 and device['IsPresent'].value
        return PowerSnapshot(present, root['OnBattery'].value, device['Percentage'].value)

    def disconnect(self):
        if self.bus is not None:
            self.bus.disconnect()


async def run(configuration, prove, user_levels=None):
    changes = asyncio.Queue()
    notifier = SessionNotifier(configuration, changes.put_nowait)
    source = None
    controller = Controller(notifier, configuration, user_levels)
    loop = asyncio.get_running_loop()
    for number in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(number, changes.put_nowait, 'stop')
    try:
        await notifier.connect()
        if prove:
            # No PowerSource/system bus is constructed in this capability.
            for fixture in configuration['proof_events']:
                effect = await controller.update(PowerSnapshot.decode(fixture['state']))
                if effect != fixture['expect']:
                    raise RuntimeError('causal proof effect mismatch')
                event('proof-step', name=fixture['name'], effect=effect)
            return
        source = PowerSource(changes.put_nowait)
        await source.connect()
        changes.put_nowait('power')
        while True:
            cause = await changes.get()
            if cause == 'stop':
                break
            if cause == 'server':
                controller.server_replaced()
                if notifier.owner is None:
                    await notifier.bind()
            await controller.update(await source.snapshot())
    finally:
        try:
            await controller.withdraw()
        finally:
            if source is not None:
                source.disconnect()
            notifier.disconnect()
            for number in (signal.SIGINT, signal.SIGTERM):
                loop.remove_signal_handler(number)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('capability', choices=('run', 'prove'))
    parser.add_argument('configuration', type=Path)
    parser.add_argument('--user-levels', type=Path)
    arguments = parser.parse_args()
    configuration = json.loads(arguments.configuration.read_text())
    if arguments.capability == 'prove':
        configuration['app_name'] += ' proof ' + uuid.uuid4().hex
    asyncio.run(run(configuration, arguments.capability == 'prove', arguments.user_levels))


if __name__ == '__main__':
    main()
