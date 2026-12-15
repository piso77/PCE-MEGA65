"""Release hooks of PCE-MEGA65 for the generic make_release.py (a copy of the one of C64MEGA65),
from the hooks of SMS-MEGA65 V1.0 (which come from Lynx-MEGA65 V1.0).

make_release.py imports this module when present. The release policy is in CORE/release.toml;
the hooks do what the toml cannot express:

  validate(ctx)       before the release folder is written: CFG_FILE in CORE/vhdl/config.vhd
                      and shell_config.filename in CORE/release.toml must name the same file
                      (as C64MEGA65's guard), and doc/release-README.md and AUTHORS must exist.
  after_package(ctx)  after the standard packaging: the standalone README.md for Filehost users
                      (doc/release-README.md), AUTHORS (the credits and the license facts of
                      the PC Engine core), the empty backup RAM bram.sav (2048 bytes: the
                      formatted, empty backup RAM of CORE/sd/make_bram_sav.py, which the core
                      also has without a file), the empty Memory Base 128 mb128.sav (131,072
                      bytes of 00h: an MB128 that was never formatted), the check of the
                      release folder (exactly the expected files: never a System Card, a
                      HuCard or anything else) and the ZIP <file_base>-<version>.zip next to
                      the release folder, read back and checked the same way.

The core cannot create files on the SD card (the Shell writes only into files that exist), so
the release ships the two save files.

The pure functions (cfg_name_problems, expected_names, release_problems, bram_sav, mb128_sav)
are also run by CORE/m2m-rom/tests/release_test.py.

done by Paolo Pisati <p.pisati@gmail.com> in 2026 and licensed under GPL v3
"""

import re
import zipfile
from pathlib import Path

BRAM_BYTES = 2048              # the backup RAM of the core (pce_bram_sd.vhd): 2 KB, 4 sectors
MB128_BYTES = 131072           # the Memory Base 128 (mb128.sv): 128 KB, 256 sectors
RELEASE_README = Path("doc") / "release-README.md"
AUTHORS = Path("AUTHORS")

# Extensions that must never be in a release: HuCards (.pce .sgx .bin; also the test HuCards of
# CORE/sim), CD images and System Cards (.cue .iso .chd .rom), ROM and memory images, archives,
# pictures. Everything else that is not a release file is refused too (a game's .sav included).
FORBIDDEN_EXT = (".pce", ".sgx", ".bin", ".cue", ".iso", ".chd", ".rom", ".img", ".mif", ".zip",
                 ".7z", ".gz", ".hex", ".png", ".jpg")

_CFG_FILE_RE = re.compile(r"constant\s+CFG_FILE\s*:\s*string\s*:=\s*(?P<rhs>[^;]+);")


def cfg_name_problems(config_text, version, toml_filename):
    """CFG_FILE of config.vhd against shell_config.filename of release.toml; [] if they agree."""
    match = _CFG_FILE_RE.search(config_text)
    if not match:
        return ["no `constant CFG_FILE : string := ...;` in CORE/vhdl/config.vhd"]
    rhs = re.sub(r"\s+", " ", match.group("rhs").strip())
    want = '"/pce/pcemega65-" & CORE_VERSION & ".cfg"'
    if rhs != want:
        return ["CFG_FILE is %s, expected %s (update this guard and release.toml together)"
                % (rhs, want)]
    core_name = "pcemega65-%s.cfg" % version
    toml_name = toml_filename.format(version=version, file_base="", display_name="", rev="",
                                     rev_lower="")
    if toml_name != core_name:
        return ["the core opens /pce/%s, release.toml ships %s" % (core_name, toml_name)]
    return []


def bram_sav():
    """The empty backup RAM of a release: formatted ("HUBM", the end of the backup RAM 8800h,
    the next free byte 8010h), no saves; what the core has without a file (init_ram of
    pce_bram_sd.vhd) and what CORE/sd/make_bram_sav.py writes."""
    return b"HUBM" + bytes([0x00, 0x88, 0x10, 0x80]) + bytes(BRAM_BYTES - 8)


def mb128_sav():
    """The empty Memory Base 128 of a release: never formatted (the first game that saves
    formats it), as on a MiSTer without a .sav file."""
    return bytes(MB128_BYTES)


def expected_names(file_base, version, targets):
    """The exact file list of a release folder."""
    names = {"pcemega65-%s.cfg" % version, "VERSIONS.md", "README.md", "AUTHORS", "bram.sav",
             "mb128.sav"}
    for rev in targets:
        names.add("%s-%s-%s.bit" % (file_base, version, rev))
        names.add("%s-%s-%s.cor" % (file_base, version, rev))
    return names


def release_problems(names, file_base, version, targets):
    """The problems of a release file list (names relative to the release folder); [] if none."""
    problems = []
    for name in sorted(names):
        base = name.rsplit("/", 1)[-1].lower()
        if "/" in name:
            problems.append("a subfolder in the release: %s" % name)
        if base.endswith(FORBIDDEN_EXT):
            problems.append("must never be in a release: %s" % name)
    want = expected_names(file_base, version, targets)
    for name in sorted(set(names) - want):
        problems.append("not a release file: %s" % name)
    for name in sorted(want - set(names)):
        problems.append("missing: %s" % name)
    return problems


def validate(ctx):
    """Before the release folder is written."""
    if ctx.config.shell_config_enabled:
        text = (ctx.repo / "CORE" / "vhdl" / "config.vhd").read_text(encoding="utf-8",
                                                                     errors="replace")
        problems = cfg_name_problems(text, ctx.version, ctx.config.shell_config_filename)
        if problems:
            raise ValueError("; ".join(problems))
    for doc in (RELEASE_README, AUTHORS):
        if not (ctx.repo / doc).is_file():
            raise ValueError("%s is missing (a file of the release)" % doc)
    return None


def after_package(ctx):
    """The extras, the check of the folder and the ZIP; returns their paths."""
    out = ctx.out
    zip_path = out.parent / (out.name + ".zip")
    if zip_path.exists():                       # a failed run leaves no ZIP of an earlier one
        zip_path.unlink()
    readme = out / "README.md"
    ctx.copy_preserving_timestamps(ctx.repo / RELEASE_README, readme)
    authors = out / "AUTHORS"
    ctx.copy_preserving_timestamps(ctx.repo / AUTHORS, authors)
    bram = out / "bram.sav"
    bram.write_bytes(bram_sav())
    mb128 = out / "mb128.sav"
    mb128.write_bytes(mb128_sav())

    names = sorted(p.name if p.is_file() else p.name + "/" for p in out.iterdir())
    problems = release_problems(names, ctx.config.file_base, ctx.version, ctx.targets)
    if problems:
        raise ValueError("release folder %s: %s" % (out, "; ".join(problems)))

    folder = out.name
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as z:
        for name in names:
            z.write(out / name, folder + "/" + name)
    with zipfile.ZipFile(zip_path) as z:
        entries = z.namelist()
        bad = z.testzip()
        bram_in_zip = z.read(folder + "/bram.sav")
        mb128_in_zip = z.read(folder + "/mb128.sav")
    if bad is not None:
        raise ValueError("%s: CRC error in %s" % (zip_path, bad))
    outside = [e for e in entries if not e.startswith(folder + "/")]
    if outside:
        raise ValueError("%s: entries outside %s/: %s" % (zip_path, folder, outside))
    problems = release_problems([e[len(folder) + 1:] for e in entries], ctx.config.file_base,
                                ctx.version, ctx.targets)
    if problems:
        raise ValueError("%s: %s" % (zip_path, "; ".join(problems)))
    if bram_in_zip != bram_sav():
        raise ValueError("%s: bram.sav is not the formatted, empty backup RAM" % zip_path)
    if mb128_in_zip != mb128_sav():
        raise ValueError("%s: mb128.sav is not %d bytes of 00h" % (zip_path, MB128_BYTES))
    return [readme, authors, bram, mb128, zip_path]
