# Sign the EFI binaries a UEFI image boots, during the build, through the
# signer beside it.
#
# The platform used to sign after the build, over the .efi files in the deploy
# directory. By then the disk image was already assembled: wic copies the
# bootloader and the kernel out of the deploy directory into the EFI system
# partition while BitBake runs, so the .wic shipped the unsigned copies and a
# board enforcing Secure Boot refused to boot it, while the loose files beside
# it looked signed.
#
# So each binary is signed where it is made: in the do_deploy of the recipe
# that deploys it, before any image reads it, and into shared state as signed.
#   - the bootloader the firmware starts: systemd-boot or grub-efi
#   - the kernel, whose EFI stub the bootloader hands to the firmware's
#     LoadImage, which verifies it against db like the bootloader
#
# Signing goes through EMBEDFORGE_UEFI_SIGNER, the platform's wrapper, which
# forwards the file to the signer over its socket: the private key is in the
# signer, never in this build. Each signed file is then checked against the
# db certificate, so a signer that answered with anything else fails here.
#
# Inherited globally (INHERIT) by a build whose secure boot method is uefi;
# the recipes it touches are chosen below, everything else is unaffected.

EMBEDFORGE_UEFI_SIGNER ??= "/usr/local/bin/fit-sign-sidecar --sign-efi"
EMBEDFORGE_UEFI_CERT ??= "/workspace/secure-boot-certs/db.crt"

# The tasks below run with BitBake's own PATH, which holds only the host tools
# it lists: the wrapper needs curl to reach the signer's socket, and the check
# needs sbverify. Both are in the platform's build images. Non-fatal so that a
# machine without them fails in the task, with the reason, rather than at parse.
HOSTTOOLS_NONFATAL += "curl sbverify"

python __anonymous () {
    import os
    if bb.data.inherits_class('native', d) or bb.data.inherits_class('nativesdk', d) or bb.data.inherits_class('cross', d):
        return
    pn = d.getVar('PN') or ''
    globs = ''
    if bb.data.inherits_class('kernel', d):
        globs = d.getVar('KERNEL_IMAGETYPE') or ''
    elif pn.startswith('systemd-boot'):
        globs = 'systemd-boot*.efi'
    elif pn.startswith('grub-efi'):
        globs = 'grub-efi-boot*.efi'
    if not globs:
        return
    d.setVar('EMBEDFORGE_UEFI_SIGN_GLOBS', globs)
    d.appendVarFlag('do_deploy', 'postfuncs', ' embedforge_uefi_sign_deploy')
    # Another certificate must give other bytes, not ones restored from the
    # shared state cache signed with the previous key.
    cert = d.getVar('EMBEDFORGE_UEFI_CERT')
    d.appendVarFlag('do_deploy', 'file-checksums', ' %s:%s' % (cert, os.path.exists(cert)))
}

embedforge_uefi_sign_deploy() {
	if [ ! -r "${EMBEDFORGE_UEFI_CERT}" ]; then
		bbfatal "UEFI secure boot is enabled but ${EMBEDFORGE_UEFI_CERT} is missing, so nothing could be checked after signing"
	fi
	done_files=""
	signed=0
	for pattern in ${EMBEDFORGE_UEFI_SIGN_GLOBS}; do
		for f in ${DEPLOYDIR}/$pattern; do
			[ -e "$f" ] || continue
			real=$(readlink -f "$f")
			[ -f "$real" ] || continue
			# The deploy directory names one file several times (versioned
			# name and links); it is signed once.
			case " $done_files " in *" $real "*) continue ;; esac
			done_files="$done_files $real"
			if ! ${EMBEDFORGE_UEFI_SIGNER} "$real"; then
				bbfatal "signing $(basename "$real") failed; a UEFI image must not ship it unsigned"
			fi
			if ! sbverify --cert "${EMBEDFORGE_UEFI_CERT}" "$real" >/dev/null 2>&1; then
				bbfatal "$(basename "$real") does not verify against ${EMBEDFORGE_UEFI_CERT} after signing"
			fi
			signed=$(expr $signed + 1)
		done
	done
	if [ "$signed" -eq 0 ]; then
		bbfatal "${PN} deployed no EFI binary matching '${EMBEDFORGE_UEFI_SIGN_GLOBS}' to sign"
	fi
	bbnote "signed $signed EFI binary/binaries of ${PN} for UEFI secure boot"
}
