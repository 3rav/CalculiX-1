#!/usr/bin/env bash
# Build the CPU-only LP64 PaStiX 6.4.0 release with the MSYS2 toolchain.
# Use a private prefix so that the installed MSYS2 PaStiX remains untouched.
set -euo pipefail

if [[ "$#" != 1 || "${MSYSTEM:-}" != UCRT64 ]]; then
  echo "Usage (in MSYS2 UCRT64): $0 INSTALL_PREFIX" >&2
  exit 1
fi

prefix="$(cygpath -am "$1")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"

curl --fail --location --retry 3 \
  https://files.inria.fr/pastix/releases/v6/pastix-6.4.0.tar.gz \
  --output pastix-6.4.0.tar.gz
echo '891d426188eed56c1075fb34d2d80132593a1536ffc05cf333567f68a4811e55  pastix-6.4.0.tar.gz' | sha256sum --check
mkdir src
tar -xf pastix-6.4.0.tar.gz -C src --strip-components=1

cmake -S src -B build -G Ninja \
  -DCMAKE_C_COMPILER=gcc -DCMAKE_Fortran_COMPILER=gfortran \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_INSTALL_LIBDIR=lib \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
  -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF -DBUILD_DOCUMENTATION=OFF \
  -DPASTIX_INT64=OFF -DPASTIX_WITH_STARPU=OFF -DPASTIX_WITH_PARSEC=OFF \
  -DPASTIX_WITH_CUDA=OFF -DPASTIX_WITH_MPI=OFF \
  -DPASTIX_ORDERING_PTSCOTCH=OFF -DPASTIX_ORDERING_SCOTCH=ON \
  -DPASTIX_ORDERING_METIS=ON -DPASTIX_WITH_EXTERNAL_SPM=OFF \
  -DPASTIX_WITH_FORTRAN=OFF \
  -DBLA_SIZEOF_INTEGER=4
cmake --build build --parallel 4

# SPM 6.4.0's generated install script can contain native Windows
# separators in the paths of its generated precision headers. CMake
# interprets \s as an invalid escape. Normalize only these header paths,
# not arbitrary escape sequences elsewhere in the install script.
sed -i 's@/include\\spm\\@/include/spm/@g' build/spm/cmake_install.cmake
cmake --install build
for archive in pastix pastix_kernels spm; do
  test -f "$prefix/lib/lib$archive.a"
done
test -f "$prefix/include/pastix.h"
test -f "$prefix/include/spm.h"
