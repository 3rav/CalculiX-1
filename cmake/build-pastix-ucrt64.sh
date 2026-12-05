#!/usr/bin/env bash
# Build CPU-only PaStiX 6.4.0 with matching LP64 or ILP64 indices.
# Use a private prefix so that the installed MSYS2 PaStiX remains untouched.
set -euo pipefail

if [[ "$#" -lt 1 || "$#" -gt 2 || "${MSYSTEM:-}" != UCRT64 ]]; then
  echo "Usage (in MSYS2 UCRT64): $0 INSTALL_PREFIX [4|8]" >&2
  exit 1
fi

index_bytes="${2:-4}"
blas_args=()
case "$index_bytes" in
  4) int64=OFF; metis=ON ;;
  8)
    int64=ON; metis=OFF
    # MSYS2 SCOTCH64 conflicts with SCOTCH; use a separate environment.
    # Select the ILP64 OpenBLAS library and headers, including its C interfaces.
    mingw_prefix="$(cygpath -am "$MINGW_PREFIX")"
    blas_args+=(
      "-DBLA_VENDOR=OpenBLAS"
      "-DBLA_PREFER_PKGCONFIG=ON"
      "-DBLA_PKGCONFIG_BLAS=openblas64"
      "-DBLA_PKGCONFIG_LAPACK=openblas64"
      # LAPACKE's integer typedef is controlled by LAPACK_ILP64, not BLA_SIZEOF_INTEGER.
      "-DCMAKE_C_FLAGS=-I$mingw_prefix/include/openblas64 -DLAPACK_ILP64"
      # Isolate the SCOTCH64 ordering path from threaded SCOTCH contexts.
      # This does not disable the parallel PaStiX numerical factorization/solve.
      "-DPASTIX_ORDERING_SCOTCH_MT=OFF"
      "-DCBLAS_INCDIR=$mingw_prefix/include/openblas64"
      "-DLAPACKE_INCDIR=$mingw_prefix/include/openblas64"
    )
    ;;
  *) echo "Integer size must be 4 or 8" >&2; exit 1 ;;
esac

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
  -DCMAKE_BUILD_TYPE="${CCX_PASTIX_BUILD_TYPE:-Release}" \
  -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_INSTALL_LIBDIR=lib \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
  -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF -DBUILD_DOCUMENTATION=OFF \
  -DPASTIX_INT64="$int64" -DPASTIX_WITH_STARPU=OFF -DPASTIX_WITH_PARSEC=OFF \
  -DPASTIX_WITH_CUDA=OFF -DPASTIX_WITH_MPI=OFF \
  -DPASTIX_ORDERING_PTSCOTCH=OFF -DPASTIX_ORDERING_SCOTCH=ON \
  -DPASTIX_ORDERING_METIS="$metis" -DPASTIX_WITH_EXTERNAL_SPM=OFF \
  -DPASTIX_WITH_FORTRAN=OFF \
  -DBLA_SIZEOF_INTEGER="$index_bytes" "${blas_args[@]}"
cmake --build build --parallel 4

# The SPM bundled with PaStiX 6.4.0 has a generated install script that can contain native Windows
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
