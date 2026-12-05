# Full-static link profile for GCC/gfortran on MSYS2 UCRT64.
# Use the LP64 archives from the selected MinGW prefix.

if(NOT CCX_FULL_STATIC OR NOT MINGW)
  message(FATAL_ERROR "StaticWindows.cmake requires CCX_FULL_STATIC=ON and MinGW")
endif()
if(CALCULIX_INT64 OR NOT SPOOLES OR NOT PASTIX)
  message(FATAL_ERROR
    "MSYS2 static profile currently requires INT64=OFF, SPOOLES=ON, PASTIX=ON")
endif()

# Compiler: C:/msys64/ucrt64/bin/gcc.exe -> prefix C:/msys64/ucrt64.
get_filename_component(_ccx_gcc_bin "${CMAKE_C_COMPILER}" DIRECTORY)
get_filename_component(_ccx_gcc_prefix "${_ccx_gcc_bin}" DIRECTORY)
set(CCX_STATIC_PREFIX "${_ccx_gcc_prefix}" CACHE PATH
  "MSYS2 UCRT64 toolchain prefix")
set(CCX_STATIC_LIBDIR "${CCX_STATIC_PREFIX}/lib" CACHE PATH
  "MSYS2 UCRT64 static archive directory")

message(STATUS "CalculiX: full-static MSYS2 build, libdir=${CCX_STATIC_LIBDIR}")

target_include_directories(ccx PUBLIC
  "${CCX_STATIC_PREFIX}/include"
  "${CCX_STATIC_PREFIX}/include/spooles"
)

# Find OpenMP for feature checking, but do not link imported OpenMP targets;
# they would reintroduce libgomp.dll.a into the final link line.
target_compile_options(ccx PUBLIC
  "$<$<COMPILE_LANGUAGE:C>:-fopenmp>"
  "$<$<COMPILE_LANGUAGE:Fortran>:-fopenmp>"
)

set(_ccx_win_archive_names
  spooles
  arpack           # NB: LP64, NEVER arpack_64
  pastix
  metis            # needed by PaStiX; omitted by its pkg-config --static line
  pastix_kernels
  spm
  hwloc
  ltdl
  scotch
  scotcherr
  z
  openblas
  gomp
  gfortran
  quadmath
)

set(_ccx_win_archives "")
foreach(_name IN LISTS _ccx_win_archive_names)
  set(_path "${CCX_STATIC_LIBDIR}/lib${_name}.a")
  if(NOT EXISTS "${_path}")
    message(FATAL_ERROR "Missing required static archive: ${_path}")
  endif()
  list(APPEND _ccx_win_archives "${_path}")
endforeach()

# Detect a 64-bit PaStiX header with a 32-bit CalculiX before linking.
# Keep compile test self-contained: no PaStiX function calls are required.
include(CheckCSourceCompiles)
unset(CCX_PASTIX_INT32_HEADER CACHE)
set(_ccx_saved_required_includes "${CMAKE_REQUIRED_INCLUDES}")
set(CMAKE_REQUIRED_INCLUDES "${CCX_STATIC_PREFIX}/include")
check_c_source_compiles(
  "#include <pastix.h>\n_Static_assert(sizeof(pastix_int_t) == 4, \"PaStiX must use 32-bit indices\");\nint main(void) {return 0;}\n"
  CCX_PASTIX_INT32_HEADER)
set(CMAKE_REQUIRED_INCLUDES "${_ccx_saved_required_includes}")
if(NOT CCX_PASTIX_INT32_HEADER)
  message(FATAL_ERROR
    "Installed PaStiX headers do not confirm 32-bit pastix_int_t; "
    "cannot safely link a CalculiX LP64 build. Check PaStiX configuration.")
endif()

# CMake 3.28+ RESCAN groups archives as --start-group / --end-group on
# MinGW/GNU ld, reproducing the known working manual link command.
string(JOIN "," _ccx_win_link_group ccx ${CCX_EXTRA_LIBS} ${_ccx_win_archives})
target_link_libraries(CalculiX PRIVATE
  "$<LINK_GROUP:RESCAN,${_ccx_win_link_group}>"
  mingwthrd
  pthread
  m
  gdi32
)
target_link_options(CalculiX PRIVATE
  -static
  -static-libgcc
  -static-libgfortran
  -static-libstdc++
)
