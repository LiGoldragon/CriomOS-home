"""Reapply the narrow paste formatter patch to Claude's pinned Linux x86-64 ELF.

The minified names, module names and file offsets are inputs, not constants.
The Bun serialization and the formatter/neutralizer syntax are a contract:
reject a different or ambiguous contract instead of shipping a stock binary.
"""
import mmap
import re
import struct
import sys
from dataclasses import dataclass


ELF = struct.Struct("<16sHHIQQQIHHHHHH")
SECTION = struct.Struct("<IIQQQQIIQQ")
BUN_OFFSETS = struct.Struct("<QIIIIII")
MODULE = struct.Struct("<12I4B")
TRAILER = b"\n---- Bun! ----\n"
# Source and linked bytecode, with the module-table layout described below.
# A changed flag set can change the header or table; do not guess at it.
BUN_FLAGS = 0x3BFF
IDENT = rb"[A-Za-z_$][A-Za-z0-9_$]*"
CHUNK_PATH = rb"/\$bunfs/root/chunk-[a-z0-9]+\.js"
FORMATTER = re.compile(
    rb"(?<![A-Za-z0-9_$])function (?P<name>" + IDENT + rb")"
    rb"\((?P<body>" + IDENT + rb"),(?P<salt>" + IDENT + rb")=(?P<default>"
    + IDENT + rb")\(\)\)\{let (?P<clean>" + IDENT + rb")=(?P<normalize>"
    + IDENT + rb")\((?P=body)\);return`\n\n\$\{(?P<open>" + IDENT
    + rb")\((?P=salt)\)\}\$\{(?P=clean)\}\$\{(?P=clean)\.endsWith\(`\n`\)"
    rb'\?"":`\n`\}\$\{(?P<close>' + IDENT + rb")\((?P=salt)\)\}`\}"
)
NAMED_IMPORT = re.compile(rb'import\{([^}]+)\}from"(' + CHUNK_PATH + rb')";')
CHUNK = re.compile(CHUNK_PATH)


class UnsupportedLayout(ValueError):
    pass


def expect(condition, reason):
    if not condition:
        raise UnsupportedLayout(reason)


def in_range(offset, length, limit):
    return 0 <= offset <= limit and 0 <= length <= limit - offset


def bun_section(image):
    expect(len(image) >= ELF.size, "incomplete ELF header")
    fields = ELF.unpack_from(image)
    ident, kind, machine, version, _, _, shoff, _, ehsize, _, _, entsize, count, stridx = fields
    expect(
        ident.startswith(b"\x7fELF\x02\x01\x01")
        and kind in (2, 3)
        and machine == 62
        and version == 1
        and ehsize == ELF.size
        and entsize == SECTION.size
        and 0 < stridx < count
        and in_range(shoff, entsize * count, len(image)),
        "not the supported little-endian x86-64 ELF with section names",
    )

    def section(index):
        return SECTION.unpack_from(image, shoff + entsize * index)

    _, typ, _, _, start, size, *_ = section(stridx)
    expect(typ == 3 and in_range(start, size, len(image)), "invalid section names")
    names = image[start : start + size]
    sections = []
    for index in range(count):
        name, typ, flags, _, offset, length, *_ = section(index)
        expect(name < len(names), "ELF section name out of bounds")
        if names[name : name + 5] == b".bun\0":
            expect(typ == 1 and flags == 3, "unexpected .bun section kind/flags")
            sections.append((offset, length))
    expect(len(sections) == 1, "expected exactly one .bun section")
    offset, length = sections[0]
    expect(in_range(offset, length, len(image)), ".bun section outside ELF")
    expect(length > 8 + BUN_OFFSETS.size + len(TRAILER), "short .bun section")
    base, end = offset + 8, offset + length
    expect(struct.unpack_from("<Q", image, offset)[0] == end - base, "invalid Bun blob length")
    expect(image[end - len(TRAILER) : end] == TRAILER, "unrecognized Bun trailer")
    return base, end - len(TRAILER) - BUN_OFFSETS.size


@dataclass(frozen=True)
class Module:
    record: int
    name: bytes
    source: int
    length: int
    bytecode: int
    bytecode_length: int
    module_info: int
    module_info_length: int
    origin: bytes
    encoding: int
    loader: int
    format: int
    side: int


def modules(image):
    base, footer = bun_section(image)
    data_size, table, length, entry, argv, argv_length, flags = BUN_OFFSETS.unpack_from(
        image, footer
    )
    expect(
        data_size == footer - base and flags == BUN_FLAGS,
        f"unrecognized Bun graph flags/offsets ({flags:#x})",
    )
    expect(
        length >= MODULE.size
        and length % MODULE.size == 0
        and in_range(table, length, data_size)
        and entry < length // MODULE.size
        and in_range(argv, argv_length + 1, data_size)
        and argv >= table + length
        and image[base + argv + argv_length] == 0,
        "invalid Bun module table or entry point",
    )

    def string(offset, size):
        expect(in_range(offset, size + 1, table), "Bun module path outside string data")
        expect(image[base + offset + size] == 0, "unterminated Bun module path")
        return image[base + offset : base + offset + size]

    found = {}
    for at in range(base + table, base + table + length, MODULE.size):
        (
            name, name_len, source, source_len, _, _, bytecode, bytecode_len,
            info, info_len, origin, origin_len, encoding, loader, fmt, side,
        ) = MODULE.unpack_from(image, at)
        path = string(name, name_len)
        if not CHUNK.fullmatch(path):
            continue
        expect(path not in found, "duplicate Bun chunk name")
        expect(in_range(source, source_len, table), "source outside Bun data")
        expect(in_range(bytecode, bytecode_len, table), "bytecode outside Bun data")
        expect(in_range(info, info_len, table), "module info outside Bun data")
        found[path] = Module(
            at, path, base + source, source_len, bytecode, bytecode_len, info,
            info_len, string(origin, origin_len) if origin_len else b"",
            encoding, loader, fmt, side,
        )
    expect(found, "no recognized compiled JS chunks")
    return base, found


def same_graph_kind(first, second, base):
    for item in (first, second):
        expect(
            (item.encoding, item.loader, item.format, item.side) == (1, 1, 1, 0)
            and item.origin == item.name
            and 0 < item.bytecode < item.module_info < item.source - base
            and item.bytecode + item.bytecode_length == item.module_info
            and item.module_info_length == 0,
            "unexpected source or linked bytecode entry",
        )
    expect(first.module_info == second.module_info, "different linked bytecode payloads")


def imported_names(source):
    bindings = {}
    for names, path in NAMED_IMPORT.findall(source):
        for binding in names.split(b","):
            export, _, alias = binding.partition(b" as ")
            local = alias or export
            expect(local not in bindings, "ambiguous formatter import")
            bindings[local] = (path, export)
    return bindings


def tag_function(export, tag):
    return re.compile(
        rb"(?<![A-Za-z0-9_$])function " + re.escape(export)
        + rb"\((?P<id>" + IDENT + rb')\)\{return`' + tag
        + rb' id="\$\{(?P=id)\}">\n`\}'
    )


def check_composer_use(image, chunks, target, formatter, normalizer):
    # The interactive composer passes the formatter AND the neutralizer to
    # its expanding submit path. Recognizing an unused lookalike is not enough.
    calls = 0
    for mod in chunks.values():
        end = mod.source + mod.length
        if image.find(target.name, mod.source, end) == -1:
            continue
        source = image[mod.source:end]
        for names, imported_path in NAMED_IMPORT.findall(source):
            if imported_path != target.name:
                continue
            aliases = {}
            for binding in names.split(b","):
                export, _, alias = binding.partition(b" as ")
                aliases[export] = alias or export
            if formatter not in aliases or normalizer not in aliases:
                continue
            fmt = re.escape(aliases[formatter])
            norm = re.escape(aliases[normalizer])
            composer = re.compile(
                rb"\?" + norm + rb"\((?P<body>" + IDENT + rb")\):" + IDENT
                + rb"\((?P=body)," + IDENT + rb"," + fmt + rb"," + norm
                + rb"\)\.expanded"
            )
            calls += len(composer.findall(source))
    expect(calls == 1, f"expected one interactive composer expansion, found {calls}")


def locate_patch(image):
    base, chunks = modules(image)
    matches = []
    for mod in chunks.values():
        end = mod.source + mod.length
        if image.find(b"endsWith(`\n`)", mod.source, end) != -1:
            matches.extend((mod, match) for match in FORMATTER.finditer(image, mod.source, end))
    expect(len(matches) == 1, f"expected one paste formatter, found {len(matches)}")
    target, match = matches[0]
    f = match.groupdict()
    source = image[target.source : target.source + target.length]
    bindings = imported_names(source)
    expect(f["open"] in bindings and f["close"] in bindings, "missing tag imports")
    open_path, open_export = bindings[f["open"]]
    close_path, close_export = bindings[f["close"]]
    expect(open_path == close_path and open_path in chunks, "unexpected tag module")
    tags = chunks[open_path]
    same_graph_kind(target, tags, base)
    tag_source = image[tags.source : tags.source + tags.length]
    for name, tag in ((open_export, b"<pasted_content"), (close_export, b"</pasted_content")):
        expect(
            len(tag_function(name, tag).findall(tag_source)) == 1,
            "paste tag template does not match the formatter import",
        )
    # Make sure we kept a body normalizer for this exact tag, not an arbitrary
    # function seen next to a lookalike wrapper.
    normalizer = re.compile(
        rb"(?<![A-Za-z0-9_$])function " + re.escape(f["normalize"])
        + rb"\((?P<arg>" + IDENT + rb")\)\{return (?P<cache>" + IDENT
        + rb")\?\?=" + IDENT + rb"\(\[\{tags:\[(?P<tag>" + IDENT
        + rb")\]\}\]\),(?P=cache)\.neutralize\((?P=arg)\)\}"
    )
    norms = list(normalizer.finditer(source))
    expect(len(norms) == 1, "unrecognized formatter body neutralizer")
    local_tag = norms[0]["tag"]
    expect(local_tag in bindings, "unknown tag in body neutralizer")
    path, tag = bindings[local_tag]
    expect(
        path == open_path
        and re.search(rb'\bvar ' + re.escape(tag) + rb'="pasted_content"[,;]', tag_source),
        "body neutralizer does not reference pasted_content",
    )
    check_composer_use(image, chunks, target, f["name"], f["normalize"])
    length_offset = target.record + 28  # u32 after bytecode offset in the 52-byte record
    start, end = match.span()
    replacement = (
        b"function " + f["name"] + b"(" + f["body"] + b"," + f["salt"] + b"="
        + f["default"] + b"()){return " + f["normalize"] + b"(" + f["body"] + b");}"
    )
    expect(len(replacement) <= end - start, "replacement would change chunk length")
    expect(length_offset >= target.source + target.length, "module table overlaps JS source")
    return target, start, end, replacement.ljust(end - start, b" "), length_offset


def apply(path):
    with open(path, "r+b") as file, mmap.mmap(file.fileno(), 0) as image:
        target, start, end, replacement, length_offset = locate_patch(image)
        image[start:end] = replacement
        struct.pack_into("<I", image, length_offset, 0)
        image.flush()
    print(
        f"Claude paste formatter: patched {target.name.decode('ascii')} at {start:#x}; "
        f"disabled its bytecode length {target.bytecode_length} at {length_offset:#x}"
    )


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(f"usage: {sys.argv[0]} /path/to/writable/claude")
    try:
        apply(sys.argv[1])
    except (ValueError, OSError) as exc:
        raise SystemExit(f"Claude paste formatter refused: {exc}") from None
