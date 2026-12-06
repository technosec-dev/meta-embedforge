# Stamp OpenOCD with the source date, not the moment it was built.
#
# OpenOCD prints its build date in its version ("Open On-Chip Debugger ...
# (2026-12-05-09:42)"), taken from `date` when src/Makefile.am runs, so the
# same source gave another /usr/bin/openocd, and another root filesystem, on
# every build. Upstream OpenOCD fixed it by honouring SOURCE_DATE_EPOCH, but
# meta-oe pins an earlier commit on kirkstone through walnascar. This applies
# the same change to that line; a source that no longer has it is left alone.
#
# OE-core exports SOURCE_DATE_EPOCH to every task (bitbake.conf), here the
# recipe's own source date.

python embedforge_openocd_source_date() {
    import os
    path = os.path.join(d.getVar('S'), 'src', 'Makefile.am')
    if not os.path.exists(path):
        return
    old = '-DPKGBLDDATE=\\"`date +%F-%R`\\"'
    new = '-DPKGBLDDATE=\\"`date -u -d @$$SOURCE_DATE_EPOCH +%F-%R 2>/dev/null || date -u +%F-%R`\\"'
    with open(path) as f:
        text = f.read()
    if old in text:
        with open(path, 'w') as f:
            f.write(text.replace(old, new))
        bb.note('OpenOCD build date taken from SOURCE_DATE_EPOCH')
}
do_configure[prefuncs] += "embedforge_openocd_source_date"
