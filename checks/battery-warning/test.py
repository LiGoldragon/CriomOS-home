"""Controller and real D-Bus adapter tests, on private synthetic buses only."""
import asyncio
import contextlib
import importlib.util
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

from dbus_next import PropertyAccess
from dbus_next.aio import MessageBus
from dbus_next.service import ServiceInterface, method, dbus_property, signal

EXECUTABLE = sys.argv.pop()
CONFIGURATION_PATH = Path(sys.argv.pop())
CONFIGURATION = json.loads(CONFIGURATION_PATH.read_text())
spec = importlib.util.spec_from_file_location('battery_warning', sys.argv.pop())
warning = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = warning
spec.loader.exec_module(warning)


def discharging(percentage):
    return {'has_battery': True, 'on_battery': True, 'percentage': percentage}


PLUGGED = {**discharging(15), 'on_battery': False}


class Notifications(ServiceInterface):
    def __init__(self):
        super().__init__('org.freedesktop.Notifications')
        self.sequence = 100
        self.active = {42:'unrelated fixture'}
        self.posts = asyncio.Queue()
        self.summary = None
        self.withdrawals = asyncio.Queue()

    @method()
    def Notify(self, app:'s', replacement:'u', icon:'s', summary:'s', body:'s', actions:'as', hints:'a{sv}', timeout:'i') -> 'u':
        if replacement:
            identifier = replacement
        else:
            self.sequence += 1
            identifier = self.sequence
        self.active[identifier] = app
        self.summary = summary
        self.posts.put_nowait((identifier, replacement, hints['urgency'].value, hints['category'].value, timeout))
        return identifier

    @method()
    def CloseNotification(self, identifier:'u'):
        assert identifier != 42
        assert identifier in self.active
        del self.active[identifier]
        self.withdrawals.put_nowait(identifier)
        self.NotificationClosed(identifier, 3)

    @signal()
    def NotificationClosed(self, identifier, reason) -> 'uu':
        return [identifier, reason]


class PowerRoot(ServiceInterface):
    def __init__(self):
        super().__init__('org.freedesktop.UPower')
        self.on_battery = False

    @method()
    def GetDisplayDevice(self) -> 'o':
        return '/org/freedesktop/UPower/devices/DisplayDevice'

    @dbus_property(access=PropertyAccess.READ)
    def OnBattery(self) -> 'b':
        return self.on_battery


class PowerDevice(ServiceInterface):
    def __init__(self):
        super().__init__('org.freedesktop.UPower.Device')
        self.percentage = 80.0

    @dbus_property(access=PropertyAccess.READ)
    def Type(self) -> 'u':
        return 2

    @dbus_property(access=PropertyAccess.READ)
    def IsPresent(self) -> 'b':
        return True

    @dbus_property(access=PropertyAccess.READ)
    def Percentage(self) -> 'd':
        return self.percentage


class LoginManager(ServiceInterface):
    def __init__(self):
        super().__init__('org.freedesktop.login1.Manager')

    @signal()
    def PrepareForSleep(self, entering) -> 'b':
        return entering


class BatteryWarningTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        configuration = Path(self.temporary.name) / 'bus.conf'
        configuration.write_text('<busconfig><type>session</type><listen>unix:tmpdir=' +
            self.temporary.name + '</listen><auth>EXTERNAL</auth><policy context="default">' +
            '<allow user="*"/><allow own="*"/><allow send_destination="*"/>' +
            '<allow receive_sender="*"/></policy></busconfig>')
        self.daemon = await asyncio.create_subprocess_exec('dbus-daemon','--config-file='+str(configuration),
            '--nofork','--print-address=1',stdout=asyncio.subprocess.PIPE,stderr=asyncio.subprocess.PIPE)
        address = (await self.daemon.stdout.readline()).decode().strip()
        if not address:
            _, diagnostic = await self.daemon.communicate()
            self.temporary.cleanup()
            raise RuntimeError('private fixture bus failed: ' + diagnostic.decode())
        self.environment = mock.patch.dict(os.environ,{'DBUS_SESSION_BUS_ADDRESS':address,'DBUS_SYSTEM_BUS_ADDRESS':address})
        self.environment.start()
        self.bus = await MessageBus(bus_address=address).connect()
        self.notifications = Notifications()
        self.root = PowerRoot()
        self.device = PowerDevice()
        self.login = LoginManager()
        self.bus.export('/org/freedesktop/Notifications',self.notifications)
        self.bus.export('/org/freedesktop/UPower',self.root)
        self.bus.export('/org/freedesktop/UPower/devices/DisplayDevice',self.device)
        self.bus.export('/org/freedesktop/login1', self.login)
        await self.bus.request_name('org.freedesktop.Notifications')
        await self.bus.request_name('org.freedesktop.UPower')
        await self.bus.request_name('org.freedesktop.login1')
        self.notifier = warning.SessionNotifier(CONFIGURATION,lambda cause:None)
        await self.notifier.connect()
        self.controller = warning.Controller(self.notifier,CONFIGURATION)

    async def asyncTearDown(self):
        await self.controller.withdraw()
        self.notifier.disconnect()
        self.bus.disconnect()
        self.daemon.terminate()
        await self.daemon.wait()
        self.environment.stop()
        self.temporary.cleanup()

    async def update(self, value):
        return await self.controller.update(warning.PowerSnapshot.decode(value))

    async def test_five_levels_once_with_one_owned_notice(self):
        identifier = None
        for percentage, timeout, urgency in [(79, 6000, 1), (50, 6000, 1),
                (35, 6000, 1), (25, 6000, 1), (15, 0, 2)]:
            self.assertEqual('posted', await self.update(discharging(percentage)))
            seen, replaces, urgency_seen, category, expires = self.notifications.posts.get_nowait()
            self.assertEqual(identifier or 0, replaces)
            self.assertEqual((urgency, timeout), (urgency_seen, expires))
            self.assertEqual('device.battery.urgent' if urgency == 2 else 'device.battery', category)
            self.assertEqual('unchanged', await self.update(discharging(percentage - 0.1)))
            self.assertEqual({42, seen}, set(self.notifications.active))
            identifier = seen
        self.assertEqual('withdrawn', await self.update(PLUGGED))
        self.assertEqual(identifier, self.notifications.withdrawals.get_nowait())
        self.assertEqual({42}, set(self.notifications.active))
        self.assertEqual('posted', await self.update(discharging(80)))

    async def test_start_and_fall_skip_intermediate_levels(self):
        self.assertEqual('unchanged', await self.update({**discharging(14), 'has_battery':False}))
        self.assertEqual('posted', await self.update(discharging(76)))
        self.assertEqual('posted', await self.update(discharging(24)))
        self.assertEqual(3, self.controller.level)
        self.assertEqual(2, self.notifications.posts.qsize())
        self.assertEqual('unchanged', await self.update(discharging(50)))
        self.assertEqual('unchanged', await self.update(discharging(24)))
        await self.update(PLUGGED)
        self.assertEqual('posted', await self.update(discharging(14)))
        self.assertEqual(4, self.controller.level)

    async def test_click_does_not_repost_until_plug(self):
        await self.update(discharging(15))
        notice = self.controller.notice
        self.notifications.active.pop(notice.identifier)
        self.notifications.NotificationClosed(notice.identifier, 2)
        await asyncio.wait_for(asyncio.shield(notice.closed), 5)
        self.assertEqual('unchanged', await self.update(discharging(10)))
        self.assertEqual('unchanged', await self.update(PLUGGED))
        self.assertTrue(self.notifications.withdrawals.empty())
        self.assertEqual('posted', await self.update(discharging(14)))

    async def test_earlier_level_can_be_clicked_by_data(self):
        cfg = {**CONFIGURATION, 'unplugged': {**CONFIGURATION['unplugged'], 'dismissal':'Clicked'}}
        self.controller = warning.Controller(self.notifier, cfg)
        self.assertEqual('posted', await self.update(discharging(70)))
        self.assertEqual(0, self.notifications.posts.get_nowait()[-1])

    async def test_proof_capability_never_constructs_power_source(self):
        cfg = {**CONFIGURATION, 'proof_events': [
            {'name': 'start', 'state': discharging(70), 'expect': 'posted'},
            {'name': 'charging', 'state': PLUGGED, 'expect': 'withdrawn'}]}
        with mock.patch.object(warning, 'PowerSource', side_effect=AssertionError('hardware source forbidden')):
            await warning.run(cfg, True)
        self.assertEqual({42:'unrelated fixture'}, self.notifications.active)

    @contextlib.asynccontextmanager
    async def service(self, user_levels=None):
        args = [] if user_levels is None else ['--user-levels', str(user_levels)]
        process = await asyncio.create_subprocess_exec(
            EXECUTABLE, 'run', str(CONFIGURATION_PATH), *args, stderr=asyncio.subprocess.PIPE)
        try:
            yield
        finally:
            if process.returncode is None:
                process.terminate()
            try:
                _, diagnostic = await asyncio.wait_for(process.communicate(), 5)
            except TimeoutError:
                process.kill()
                await process.wait()
                raise
            self.assertEqual(0, process.returncode, diagnostic.decode())

    async def expect_post(self, entry, *, timeout, urgency):
        identifier, _, seen_urgency, _, seen_timeout = await asyncio.wait_for(
            self.notifications.posts.get(), 5)
        self.assertEqual(entry['summary'].format(percentage=self.device.percentage),
                         self.notifications.summary)
        self.assertEqual((urgency, timeout), (seen_urgency, seen_timeout))
        return identifier

    async def expect_no_post(self):
        with self.assertRaises(TimeoutError):
            await asyncio.wait_for(self.notifications.posts.get(), .2)

    async def test_service_start_reads_level_without_upower_signal(self):
        self.root.on_battery = True
        self.device.percentage = 32.0
        async with self.service():
            await self.expect_post(CONFIGURATION['levels'][1],
                                   timeout=CONFIGURATION['fading_ms'], urgency=1)
            await self.expect_no_post()

    async def test_service_reads_new_level_only_on_resume(self):
        self.root.on_battery = True
        self.device.percentage = 72.0
        async with self.service():
            await self.expect_post(CONFIGURATION['unplugged'],
                                   timeout=CONFIGURATION['fading_ms'], urgency=1)
            self.device.percentage = 13.0
            self.login.PrepareForSleep(True)
            await self.expect_no_post()
            self.login.PrepareForSleep(False)
            await self.expect_post(CONFIGURATION['levels'][-1], timeout=0, urgency=2)
            self.login.PrepareForSleep(False)
            await self.expect_no_post()

    async def test_service_reads_personal_levels_live_without_home_rebuild(self):
        self.root.on_battery = True
        self.device.percentage = 58.0
        path = Path(self.temporary.name) / 'personal levels.json'
        async with self.service(path):
            await self.expect_post(CONFIGURATION['unplugged'],
                                   timeout=CONFIGURATION['fading_ms'], urgency=1)
            path.write_text(json.dumps({
                'unplugged': 'Fading',
                'levels': [
                    {'percentage': limit, 'dismissal': dismissal}
                    for limit, dismissal in [(65, 'Clicked'), (40, 'Fading'),
                                             (23, 'Fading'), (10, 'Clicked')]
                ],
            }))
            await self.expect_no_post()
            self.device.percentage = 57.0
            self.device.emit_properties_changed({'Percentage': self.device.percentage})
            identifier = await self.expect_post(CONFIGURATION['levels'][0], timeout=0, urgency=1)
            path.unlink()
            self.root.on_battery = False
            self.root.emit_properties_changed({'OnBattery': False})
            self.assertEqual(identifier, await asyncio.wait_for(self.notifications.withdrawals.get(), 5))
            self.root.on_battery = True
            self.root.emit_properties_changed({'OnBattery': True})
            await self.expect_post(CONFIGURATION['unplugged'],
                                   timeout=CONFIGURATION['fading_ms'], urgency=1)

    async def test_real_properties_changed_adapter_drives_withdrawal(self):
        changed=asyncio.Queue()
        source=warning.PowerSource(changed.put_nowait)
        try:
            await source.connect()
            self.root.on_battery=True
            self.device.percentage=19.0
            self.device.emit_properties_changed({'Percentage':19.0})
            await asyncio.wait_for(changed.get(),5)
            await self.controller.update(await source.snapshot())
            identifier=self.controller.notice.identifier
            self.root.on_battery=False
            self.root.emit_properties_changed({'OnBattery':False})
            await asyncio.wait_for(changed.get(),5)
            self.assertEqual('withdrawn',await self.controller.update(await source.snapshot()))
            self.assertEqual(identifier,await self.notifications.withdrawals.get())
        finally:
            source.disconnect()


if __name__ == '__main__':
    unittest.main()
