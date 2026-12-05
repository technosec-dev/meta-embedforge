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
    # The recipe's own name, matched exactly: systemd-bootconf, which only
    # writes the loader's configuration, and systemd-bootchart share the
    # prefix and make no EFI binary.
    bpn = d.getVar('BPN') or ''
    deployed = installed = ''
    if bb.data.inherits_class('kernel', d):
        imagetype = d.getVar('KERNEL_IMAGETYPE') or ''
        deployed = imagetype
        installed = '/boot/%s*' % imagetype if imagetype else ''
    elif bpn in ('systemd-boot', 'grub-efi'):
        deployed = 'systemd-boot*.efi' if bpn == 'systemd-boot' else 'grub-efi-boot*.efi'
        installed = '%s/*.efi' % (d.getVar('EFI_FILES_PATH') or '/boot/EFI/BOOT')
    if not deployed:
        return
    # Both copies: the deploy directory's, which wic's bootimg-efi copies into
    # the EFI system partition, and the installed one under /boot, which a
    # layout built from the root filesystem's /boot copies instead. Each is
    # signed once, from its unsigned original.
    d.setVar('EMBEDFORGE_UEFI_SIGN_GLOBS', deployed)
    d.setVar('EMBEDFORGE_UEFI_SIGN_INSTALLED', installed)
    d.appendVarFlag('do_deploy', 'postfuncs', ' embedforge_uefi_sign_deploy')
    if installed:
        d.appendVarFlag('do_install', 'postfuncs', ' embedforge_uefi_sign_install')
        d.appendVarFlag('do_install', 'file-checksums', ' %s:%s' % (d.getVar('EMBEDFORGE_UEFI_CERT'), os.path.exists(d.getVar('EMBEDFORGE_UEFI_CERT'))))
    # Another certificate must give other bytes, not ones restored from the
    # shared state cache signed with the previous key.
    cert = d.getVar('EMBEDFORGE_UEFI_CERT')
    d.appendVarFlag('do_deploy', 'file-checksums', ' %s:%s' % (cert, os.path.exists(cert)))
}

# embedforge_uefi_sign_files <dir> <patterns> <where>: sign every regular file
# the patterns name under dir, once each, and check it against the db
# certificate. Fails when nothing matched.
embedforge_uefi_sign_files() {
	dir="$1"; patterns="$2"; where="$3"
	if [ ! -r "${EMBEDFORGE_UEFI_CERT}" ]; then
		bbfatal "UEFI secure boot is enabled but ${EMBEDFORGE_UEFI_CERT} is missing, so nothing could be checked after signing"
	fi
	done_files=""
	signed=0
	for pattern in $patterns; do
		for f in $dir/$pattern; do
			[ -e "$f" ] || continue
			real=$(readlink -f "$f")
			[ -f "$real" ] || continue
			# A directory names one file several times (versioned name and
			# links); it is signed once. Signing a signed file again would add
			# a second signature, not replace the first.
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
		bbfatal "${PN} has no EFI binary matching '$patterns' in its $where to sign"
	fi
	bbnote "signed $signed EFI binary/binaries of ${PN} in its $where for UEFI secure boot"
}

embedforge_uefi_sign_deploy() {
	embedforge_uefi_sign_files "${DEPLOYDIR}" "${EMBEDFORGE_UEFI_SIGN_GLOBS}" "deploy directory"
}

embedforge_uefi_sign_install() {
	embedforge_uefi_sign_files "${D}" "${EMBEDFORGE_UEFI_SIGN_INSTALLED}" "installed files"
}
