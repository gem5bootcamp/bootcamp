#!/usr/bin/env bash
# Prepare the GPU full-system exercises from a Linux bootcamp environment.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
exec 9<.
flock -x 9

base=https://dist.gem5.org/dist/v24-0/gpu-fs
image=x86-ubuntu-gpu-ml-isca
kernel=vmlinux-gpu-ml-isca
kernel_sha=8b0a8ef2ec26745f6cea58cd455ac3db16e8d02de7034d7cb73b7fc81673f852

# Keep interrupted downloads beside their final names for the next invocation.
download() {
    if [[ -f "$2.part" && $(stat -c %s "$2.part") == "$3" ]]; then
        return
    fi
    curl --fail --location --retry 3 --continue-at - --output "$2.part" "$1"
}

verify_kernel() {
    printf '%s  %s\n' "$kernel_sha" "$1" | sha256sum --check --status
}

if [[ ! -e "$kernel" ]]; then
    download "$base/kernel/$kernel" "$kernel" 70679108
    verify_kernel "$kernel.part" || { echo "Kernel checksum mismatch: $kernel.part" >&2; rm -- "$kernel.part"; exit 1; }
    mv -- "$kernel.part" "$kernel"
else
    verify_kernel "$kernel" || { echo "Existing kernel checksum mismatch: $kernel" >&2; exit 1; }
fi

# A learner can modify the expanded disk during the exercise.
if [[ -f "$image" && -s "$image" ]]; then
    echo "Using existing exercise disk: $PWD/$image"
    exit 0
fi
if [[ -e "$image" ]]; then
    echo "Unexpected existing exercise disk: $PWD/$image" >&2
    exit 1
fi

archive="$image.gz"
input="$archive"
if [[ ! -e "$archive" ]]; then
    download "$base/diskimage/$archive" "$archive" 11576349908
    input="$archive.part"
fi

# Pin the compressed length and the publisher's gzip CRC32/ISIZE trailer.
# gzip validates the actual expanded stream against that trailer below.
if [[ $(stat -c %s "$input") != 11576349908 ||
      $(tail -c 8 "$input" | od -An -tx1 | tr -d ' \n') != 4c42da53000000ac ]]; then
    [[ "$input" != "$archive.part" ]] || rm -- "$input"
    echo "Unexpected image size or checksum trailer: $input" >&2
    exit 1
fi
disk_dir=$(mktemp -d "${TMPDIR:-/tmp}/gem5-gpu.XXXXXXXX")
trap 'rm -f -- "$disk_dir/$image"; rmdir -- "$disk_dir"' EXIT
if ! gzip -dc -- "$input" | dd of="$disk_dir/$image" bs=1M iflag=fullblock conv=sparse status=none; then
    status=("${PIPESTATUS[@]}")
    if [[ ${status[1]} == 0 && "$input" == "$archive.part" ]]; then
        rm -- "$input"
    fi
    exit 1
fi
if [[ "$input" != "$archive" ]]; then
    mv -- "$input" "$archive"
fi
ln -sfnT -- "$disk_dir/$image" "$image"
trap - EXIT
echo "GPU exercise ready: $PWD/$image"
