#!/usr/bin/env bash

# error codes
# 0 - exited without problems
# 1 - parameters not supported were used or some unexpected error occurred
# 2 - OS not supported by this script
# 3 - installed version of ossutil is up to date
# 4 - supported unzip tools are not availabale
# 5 - sha256 verification failed, or the checksum list is unavailable

set -e

#when adding a tool to the list make sure to also add its corresponding command further in the script
unzip_tools_list=('unzip' '7z' 'busybox')

usage() { echo "Usage: sudo -v ; curl https://gosspublic.alicdn.com/ossutil/install-test.sh | sudo bash" 1>&2; exit 1; }


#create tmp directory and move to it with macOS compatibility fallback
tmp_dir=$(mktemp -d 2>/dev/null || mktemp -d -t 'ossutil-install.XXXXXXXXXX')
cd "$tmp_dir"


#make sure unzip tool is available and choose one to work with
set +e
for tool in ${unzip_tools_list[*]}; do
    trash=$(hash "$tool" 2>>errors)
    if [ "$?" -eq 0 ]; then
        unzip_tool="$tool"
        break
    fi
done  
set -e

# exit if no unzip tools available
if [ -z "$unzip_tool" ]; then
    printf "\nNone of the supported tools for extracting zip archives (${unzip_tools_list[*]}) were found. "
    printf "Please install one of them and try again.\n\n"
    exit 4
fi

#check installed version of ossutil to determine if update is necessary
version=$(ossutil --version 2>>errors | head -n 1)
current_version=$(curl -fsS https://gosspublic.alicdn.com/ossutil/version-test.txt)

if [ "$version" = "$current_version" ]; then
    printf "\nThe latest version of ossutil ${version} is already installed.\n\n"
    exit 3
fi


#detect the platform
cmd_suffix=""
OS="$(uname)"
case $OS in
  Linux)
    OS='linux'
    ;;
  Darwin)
    OS='mac'
    binTgtDir=/usr/local/bin
    cmd_suffix='mac'
    ;;
  *)
    echo 'OS not supported'
    exit 2
    ;;
esac

OS_type="$(uname -m)"
case "$OS_type" in
  x86_64|amd64)
    OS_type='amd64'
    cmd_suffix=${cmd_suffix}'64'
    ;;
  i?86|x86)
    OS_type='386'
    cmd_suffix=${cmd_suffix}'32'
    ;;
  aarch64|arm64)
    OS_type='arm64'
    cmd_suffix=${cmd_suffix}'64'
    ;;
  arm*)
    OS_type='arm'
    cmd_suffix=${cmd_suffix}'32'
    ;;
  *)
    echo 'OS type not supported'
    exit 2
    ;;
esac


#download and unzip
version_number=${current_version#ossutil version: v}
download_link="https://gosspublic.alicdn.com/ossutil/${version_number}/ossutil-v${version_number}-${OS}-${OS_type}.zip"
ossutil_zip="ossutil-v${version_number}-${OS}-${OS_type}.zip"
checksum_link="https://gosspublic.alicdn.com/ossutil/${version_number}/ossutil-v${version_number}-sha256sum.log"

curl -fsS -o "$ossutil_zip" "$download_link"
if ! curl -fsS -o sha256sum.log "$checksum_link"; then
    printf '\nChecksum list unavailable: %s\n' "$checksum_link" >&2
    exit 5
fi

expected=""
while read -r sum name || [ -n "$sum" ]; do
    if [ "${name#\*}" = "$ossutil_zip" ]; then
        expected="$sum"
    fi
done < sha256sum.log

if [ -z "$expected" ]; then
    printf '\nNo checksum entry for %s in %s\n' "$ossutil_zip" "$checksum_link" >&2
    exit 5
fi

if hash sha256sum >/dev/null 2>&1; then
    actual=$(sha256sum "$ossutil_zip")
else
    actual=$(shasum -a 256 "$ossutil_zip")
fi
actual=${actual%% *}

if [ "$actual" != "$expected" ]; then
    printf '\nChecksum mismatch for %s\nexpected: %s\nactual:   %s\n' "$ossutil_zip" "$expected" "$actual" >&2
    exit 5
fi

unzip_dir="tmp_unzip_dir_for_ossutil"
# there should be an entry in this switch for each element of unzip_tools_list
case "$unzip_tool" in
  'unzip')
    unzip -a "$ossutil_zip" -d "$unzip_dir"
    ;;
  '7z')
    7z x "$ossutil_zip" "-o$unzip_dir"
    ;;
  'busybox')
    mkdir -p "$unzip_dir"
    busybox unzip "$ossutil_zip" -d "$unzip_dir"
    ;;
esac

cd "$unzip_dir/ossutil-v${version_number}-${OS}-${OS_type}"

#mounting ossutil to environment

case "$OS" in
  'linux')
    #binary
    cp ossutil /usr/bin/ossutil.new
    chmod 755 /usr/bin/ossutil.new
    chown root:root /usr/bin/ossutil.new
    mv /usr/bin/ossutil.new /usr/bin/ossutil
    ln -sf /usr/bin/ossutil /usr/bin/ossutil${cmd_suffix}
    ;;
  'mac')
    #binary
    mkdir -m 0555 -p ${binTgtDir}
    cp ossutil ${binTgtDir}/ossutil.new
    cp ossutil${cmd_suffix} ${binTgtDir}/ossutil${cmd_suffix}.new
    mv ${binTgtDir}/ossutil.new ${binTgtDir}/ossutil
    mv ${binTgtDir}/ossutil${cmd_suffix}.new ${binTgtDir}/ossutil${cmd_suffix}
    chmod a=x ${binTgtDir}/ossutil
    chmod a=x ${binTgtDir}/ossutil${cmd_suffix}
    ;;
  *)
    echo 'OS not supported'
    exit 2
esac


#update version variable post install
version=$(ossutil --version 2>>errors | head -n 1)

printf "\n${version} has successfully installed."
printf '\nNow run "ossutil config" for setup. Check https://help.aliyun.com/document_detail/50452.html for more details.\n\n'
exit 0
