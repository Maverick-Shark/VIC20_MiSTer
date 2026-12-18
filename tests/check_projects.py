"""Check the Quartus sources with pyslang and prepare the Icarus video test.

The sys/ template is kept byte-identical to upstream. Adapt the few constructs
that require Quartus extensions or are unsupported by Icarus in temp files only.
"""
import re
import shlex
import subprocess
import sys
from pathlib import Path

from pyslang import DiagnosticEngine, Diags
from pyslang.driver import Driver


def replace(text, pattern, replacement, expected=1):
    """Stop on template drift instead of silently testing a partial conversion."""
    result, count = re.subn(pattern, replacement, text, flags=re.MULTILINE)
    if count != expected:
        raise ValueError(f"{pattern}: expected {expected} substitutions, got {count}")
    return result


def expand_table(match):
    entries = match[1].split(",")
    if len(entries) != 256:
        raise ValueError("Unexpected HQ2x table size")
    return "\n".join(f"hqTable[{i}] = {v.strip()};" for i, v in enumerate(entries))


def prepare_template(work):
    # The table is an unpacked array. Icarus 12 needs per-element assignments.
    hq = Path("sys/hq2x.sv").read_text()
    hq = replace(hq, r"hqTable = '\{([^}]+)\};", expand_table)
    hq = replace(hq, r"output \[23:0\] Result", "output reg [23:0] Result")
    (work / "hq2x.sv").write_text(hq)

    # Signals used outside conditional generate blocks need module scope.
    mixer = Path("sys/video_mixer.sv").read_text()
    mixer = replace(mixer, r"generate\n\tif\(GAMMA && HALF_DEPTH\)",
                    "wire [DWIDTH_SD:0] R_in, G_in, B_in;\n" + r"\g<0>")
    mixer = replace(mixer, r"wire \[.*?\] ([RGB]_in)\s*=", r"assign \1 =", 6)
    (work / "video_mixer.sv").write_text(mixer)

    host = Path("sys/hps_io.sv").read_text()
    ps2 = r"^\t\t(?:reg|wire) +(?:\[\d:0\] )?(?:kbd|mouse)_(?:data|we|data_host|rd);"
    declarations = "\n".join(line.strip() for line in re.findall(ps2, host, re.M))
    host = replace(host, ps2, "", 8)
    host = replace(host, r"^always@\(posedge clk_sys\) begin : uio_block",
                   declarations + "\n" + r"\g<0>")
    (work / "hps_io.sv").write_text(host)

    # Outputs assigned by procedures must be variables in standard SV.
    ddr = Path("sys/ddr_svc.sv").read_text()
    ddr = replace(ddr, r"output( +\[7:0\] ram_bcnt,)", r"output reg\1")
    (work / "ddr_svc.sv").write_text(ddr)
    term = Path("sys/f2sdram_safe_terminator.sv").read_text()
    term = replace(term, "wire next_state_write;", "logic next_state_write;")
    term = replace(term, r"output( +.*?\b(?:burstcount|address|read|byteenable|write)_master,)",
                   r"output logic\1", 5)
    (work / "f2sdram_safe_terminator.sv").write_text(term)


# Only the Intel primitives and VHDL units are unavailable to this SV frontend.
BLACK_BOXES = {
    "ascal", "pll_hdmi_adj", "T65", "iecdrv_via6522", "VIC20", "c1530",
    "altera_pll", "altera_std_synchronizer", "altddio_out",
    "cyclonev_clkselect", "cyclonev_lcell_comb",
}


def check_project(work, revision):
    sources = subprocess.check_output(
        ["tclsh", "tests/project_sources.tcl", revision], text=True
    ).splitlines()
    top = "sys_top" if revision == "VIC20" else "ch96_top"
    args = ["slang", "-I.", f"-I{work}", "--timescale", "1ns/1ps",
            "--allow-use-before-declare", "--top", top]
    for entry in sources:
        copy = work / Path(entry).name
        args.append(str(copy) if entry.startswith("sys/") and copy.is_file() else entry)

    driver = Driver()
    driver.addStandardArgs()
    if not (driver.parseCommandLine(shlex.join(args)) and driver.processOptions()
            and driver.parseAllSources()):
        raise SystemExit(f"Cannot parse {revision}")
    compilation = driver.createCompilation()
    if "--verbose" not in sys.argv:
        driver.diagEngine.clearClients()
    errors = []
    for diag in compilation.getAllDiagnostics():
        if diag.code == Diags.UnknownModule:
            name = diag.args[0]
            if name in BLACK_BOXES or name.startswith("cyclonev_hps_interface_"):
                continue
        driver.diagEngine.issue(diag)
        if diag.isError():
            errors.append(diag)
    analysis = driver.runAnalysis(compilation)
    if driver.diagEngine.numErrors:
        errors.extend(d for d in analysis.getDiagnostics() if d.isError())
        print(DiagnosticEngine.reportAll(driver.sourceManager, errors), file=sys.stderr)
        raise SystemExit(f"Elaboration failed for {revision}")
    print(f"PASS {revision} SV elaboration ({driver.diagEngine.numWarnings} warnings)")


if __name__ == "__main__":
    # Refuse to overwrite any existing directory, especially the sys/ tree.
    work = Path(sys.argv[1])
    work.mkdir()
    prepare_template(work)
    (work / "build_id.v").write_text('`define BUILD_DATE "000000"\n')
    for revision in ("VIC20_ch96", "VIC20_ch96_mc_diag", "VIC20_ch96_mc", "VIC20"):
        check_project(work, revision)
