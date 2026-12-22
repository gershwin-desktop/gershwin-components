#!/bin/sh
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Made up for the tests, in the form of a winetricks script. Never run.
WINETRICKS_VERSION=20990101

helper_archive()
{
    filename=$1

    w_download_to archive https://example.invalid/archive.exe 0123
    w_try_cabextract -d "${W_TMP}" -L -F "${filename}" "${W_CACHE}"/archive/archive.exe
}

helper_numbered()
{
    dllname=puff9_$1

    w_try_cabextract -d "${W_TMP}" -L -F "*${dllname}*x86*" "${W_CACHE}"/puff/puff.exe

    for x in "${W_TMP}"/*.cab; do
        w_try_cabextract -d "${W_SYSTEM32_DLLS}" -L -F "${dllname}.dll" "${x}"
    done

    if test "${W_ARCH}" = "win64"; then
        for x in "${W_TMP}"/*x64.cab; do
            w_try_cabextract -d "${W_SYSTEM64_DLLS}" -L -F "${dllname}.dll" "${x}"
        done
    fi

    w_override_dlls native "${dllname}"
}

helper_controls()
{
    destdir="$1"
    shift

    w_try_7z "${destdir}" "${W_CACHE}"/controls/controls.msi "$@"
}

#w_metadata old dlls \
#    title="old.dll" \
#    installed_file1="${W_SYSTEM32_DLLS_WIN}/old.dll"

w_metadata basicrun dlls \
    title="Example Basic runtime" \
    publisher="Example" \
    media="download" \
    file1="archive.exe" \
    installed_file1="${W_SYSTEM32_DLLS_WIN}/basicvm.dll"

load_basicrun()
{
    helper_archive i386/basicvm.dl_
    w_try_cabextract --directory="${W_SYSTEM32_DLLS}" "${W_TMP}"/i386/basicvm.dl_
}

w_metadata controls dlls \
    title="Example controls" \
    media="download" \
    file1="controls.msi" \
    installed_file1="${W_SYSTEM32_DLLS_WIN}/grid.ocx"

load_controls()
{
    helper_controls "${W_SYSTEM32_DLLS}" Grid.ocx Common.ocx
    helper_controls "${W_TMP}" Mask32.ocx unused.dll
    w_try mv "${W_TMP}/Mask32.ocx" "${W_SYSTEM32_DLLS}/mask32.ocx"
    w_try_regsvr32 grid.ocx
}

w_metadata script_ocx dlls \
    title="Example script control"

load_script_ocx()
{
    w_try_cabextract --directory="${W_SYSTEM32_DLLS}" "${W_TMP}"/i386/script.oc_
}

w_metadata puff9 dlls \
    title="puff9_??.dll" \
    media="download" \
    file1="puff.exe" \
    installed_file1="${W_SYSTEM32_DLLS_WIN}/puff9_2.dll"

load_puff9()
{
    for x in "${W_TMP}"/*.cab; do
        w_try_cabextract -d "${W_SYSTEM32_DLLS}" -L -F 'puff9*.dll' "${x}"
    done
    if [ "${W_ARCH}" = "win64" ]; then
        w_try_cabextract -d "${W_SYSTEM64_DLLS}" -L -F 'puff9*.dll' "${W_TMP}/x64.cab"
    fi
    w_override_dlls native puff9_1 puff9_2
}

w_metadata puff9_2 dlls \
    title="puff9_2.dll" \
    media="download" \
    file1="puff.exe" \
    installed_file1="${W_SYSTEM32_DLLS_WIN}/puff9_2.dll"

load_puff9_2()
{
    helper_numbered 2
}

w_metadata puff9_7 dlls \
    title="puff9_7.dll"

load_puff9_7()
{
    helper_numbered 7
}

w_metadata cxxrun2015 dlls \
    title="Example C++ 2015 libraries (fw140.dll,fw140u.dll,cxx140_1.dll" \
    media="download" \
    file1="redist.x86.exe" \
    installed_file1="${W_SYSTEM32_DLLS_WIN}/fw140.dll"

load_cxxrun2015()
{
    # A comment with an apostrophe: that's fine; w_override_dlls native wrong
    w_override_dlls native,builtin api-ms-win-crt-heap-l1-1-0 cxx140
    w_try_cd "${W_CACHE}/${W_PACKAGE}"
    w_try_ms_installer "${WINE}" "${file1}" ${W_OPT_UNATTENDED:+/q}

    case "${W_ARCH}" in
        win64)
            w_override_dlls native,builtin cxx140_1
            w_try_ms_installer "${WINE}" redist.x64.exe ${W_OPT_UNATTENDED:+/q}
            ;;
    esac
}

w_metadata cxxrun2022 dlls \
    title="Example C++ 2015-2022 libraries (fw140, cxx140)" \
    media="download" \
    file1="redist.x86.exe"

load_cxxrun2022()
{
    w_try_ms_installer "${WINE}" redist.x86.exe ${W_OPT_UNATTENDED:+/q}
}

w_metadata fw140 dlls \
    title="Example C++ 2015 fw140 library; part of cxxrun2015"

load_fw140()
{
    w_try_cp_dll "${W_TMP}/win32"/F_fw140_x86 "${W_SYSTEM32_DLLS}"/fw140.dll
    for dll in fw140u.dll fw140m.dll table.tlb; do
        w_try mv "${W_TMP}/${dll}" "${W_SYSTEM32_DLLS}"
    done
    w_try_cp_dll "${W_TMP}/Deep.dll" "${W_SYSTEM32_DLLS}/Speech/Common"
    w_try cp "${W_TMP}/readme.dll" "${W_TMP}/copy.dll"
}

w_metadata fwpattern dlls \
    title="Example library with a pattern"

load_fwpattern()
{
    w_try_cabextract "${W_CACHE}"/x/redist.exe -d "${W_SYSTEM32_DLLS}" -F "fw140*.dll"
    w_try_cabextract "${W_CACHE}"/x/redist.exe -d "${W_SYSTEM32_DLLS}" -F "*.dll"
}

w_metadata only64 dlls \
    title="Example (64-bit only)" \
    installed_file1="${W_SYSTEM64_DLLS_WIN64:-does_not_exist}/sound2_0.dll"

load_only64()
{
    w_package_unsupported_win32
    w_try_cabextract -d "${W_SYSTEM64_DLLS}" -L -F 'sound*.dll' "${W_TMP}/x.cab"
    w_override_dlls native,builtin sound2_0 sound2_1
}

w_metadata only32 dlls \
    title="Example that needs a 32-bit prefix" \
    installed_file1="${W_SYSTEM32_DLLS_WIN}/database.dll"

load_only32()
{
    w_package_unsupported_win64
}

w_metadata bundle dlls \
    title="Several of the above" \
    media="manual_download"

load_bundle()
{
    w_call basicrun
    w_call controls
    w_override_dlls native stray
    w_override_dlls builtin basicvm
}

w_metadata cleaner dlls \
    title="Renames and removes"

load_cleaner()
{
    rm -f "${W_SYSTEM32_DLLS}"/removed.dll
    w_try mv -f "${W_SYSTEM32_DLLS}/CODEC.DLL" "${W_SYSTEM32_DLLS}/codec_.dll"
    w_try mv -f "${W_SYSTEM32_DLLS}/codec_.dll" "${W_SYSTEM32_DLLS}/codec.dll"
    test -f "${W_SYSTEM32_DLLS}"/kept.dll && mv "${W_SYSTEM32_DLLS}"/kept.dll "${W_SYSTEM32_DLLS}"/kept.dll.bak
    cat > "${W_TMP}"/setup.iss <<_EOF_
it's an unbalanced quote
}
w_metadata nothing dlls title="in a here-document" installed_file1="${W_SYSTEM32_DLLS_WIN}/nothing.dll"
_EOF_
    w_try_unzip "${W_SYSTEM32_DLLS}" "${W_CACHE}"/z/Media.zip Media.dll
}

w_metadata somegame apps \
    title="A program, not a library (game.dll)" \
    installed_file1="${W_SYSTEM32_DLLS_WIN}/game.dll"

load_somegame()
{
    w_call basicrun
}
