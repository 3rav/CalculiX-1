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

# PaStiX and its bundled SPM can come from a separate CPU-only installation.
# Keep the headers and all three solver archives from the same build.
set(CCX_STATIC_PASTIX_PREFIX "${CCX_STATIC_PREFIX}" CACHE PATH
  "Prefix of the static LP64 PaStiX installation")
if(CCX_STATIC_PASTIX_PREFIX STREQUAL CCX_STATIC_PREFIX)
  set(_ccx_pastix_default_libdir "${CCX_STATIC_LIBDIR}")
else()
  set(_ccx_pastix_default_libdir "${CCX_STATIC_PASTIX_PREFIX}/lib")
endif()
set(CCX_STATIC_PASTIX_LIBDIR "${_ccx_pastix_default_libdir}" CACHE PATH
  "Directory containing the matching static PaStiX and SPM archives")

message(STATUS "CalculiX: full-static MSYS2 build, libdir=${CCX_STATIC_LIBDIR}")
message(STATUS "CalculiX: static PaStiX, libdir=${CCX_STATIC_PASTIX_LIBDIR}")

if(NOT EXISTS "${CCX_STATIC_PASTIX_PREFIX}/include/pastix.h" OR
   NOT EXISTS "${CCX_STATIC_PASTIX_PREFIX}/include/spm.h")
  message(FATAL_ERROR "Matching PaStiX/SPM headers not found under CCX_STATIC_PASTIX_PREFIX")
endif()
target_include_directories(ccx BEFORE PUBLIC "${CCX_STATIC_PASTIX_PREFIX}/include")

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
  if(_name MATCHES "^(pastix|pastix_kernels|spm)$")
    set(_path "${CCX_STATIC_PASTIX_LIBDIR}/lib${_name}.a")
  else()
    set(_path "${CCX_STATIC_LIBDIR}/lib${_name}.a")
  endif()
  if(NOT EXISTS "${_path}")
    message(FATAL_ERROR "Missing required static archive: ${_path}")
  endif()
  list(APPEND _ccx_win_archives "${_path}")
endforeach()

# The stock MSYS2 PaStiX archive may depend on StarPU, which in turn can
# depend on OpenCL and other DLLs. Reject this dependency at configure time
# rather than silently adding import libraries to the full-static profile.
execute_process(
  COMMAND "${CMAKE_NM}" -u "${CCX_STATIC_PASTIX_LIBDIR}/libpastix.a"
  RESULT_VARIABLE _ccx_pastix_nm_result
  OUTPUT_VARIABLE _ccx_pastix_undefined
  ERROR_VARIABLE _ccx_pastix_nm_error
)
if(NOT _ccx_pastix_nm_result STREQUAL "0")
  message(FATAL_ERROR "Cannot inspect static PaStiX archive: ${_ccx_pastix_nm_error}")
endif()
if(_ccx_pastix_undefined MATCHES "pastix_starpu_init|pastix_starpu_finalize|starpu_sparse_matrix_init")
  message(FATAL_ERROR
    "Static PaStiX requires StarPU. For a self-contained CalculiX executable, "
    "build PaStiX 6.4.0 with PASTIX_WITH_STARPU=OFF and "
    "set CCX_STATIC_PASTIX_PREFIX to that installation (see INSTALL.md).")
endif()
unset(_ccx_pastix_undefined)

# Detect a 64-bit PaStiX header with a 32-bit CalculiX before linking.
# Keep compile test self-contained: no PaStiX function calls are required.
include(CheckCSourceCompiles)
unset(CCX_PASTIX_INT32_HEADER CACHE)
set(_ccx_saved_required_includes "${CMAKE_REQUIRED_INCLUDES}")
set(CMAKE_REQUIRED_INCLUDES "${CCX_STATIC_PASTIX_PREFIX}/include;${CCX_STATIC_PREFIX}/include")
check_c_source_compiles(
  "#include <pastix.h>\n_Static_assert(sizeof(pastix_int_t) == 4, \"PaStiX must use 32-bit indices\");\nint main(void) {return 0;}\n"
  CCX_PASTIX_INT32_HEADER)
set(CMAKE_REQUIRED_INCLUDES "${_ccx_saved_required_includes}")
if(NOT CCX_PASTIX_INT32_HEADER)
  message(FATAL_ERROR
    "Installed PaStiX headers do not confirm 32-bit pastix_int_t; "
    "cannot safely link a CalculiX LP64 build. Check PaStiX configuration.")
endif()

# CMake can append the implicit libraries detected during the Fortran
# compiler probe to a C-driven link. An explicit -lgcc_s on that list
# is not overridden by the driver's -static-libgcc option.
# Resolve the compiler's own static GCC/SEH archives without relying on
# the unversioned MSYS2 library directory.
foreach(_archive IN ITEMS libgcc.a libgcc_eh.a)
  execute_process(
    COMMAND "${CMAKE_C_COMPILER}" "-print-file-name=${_archive}"
    RESULT_VARIABLE _ccx_gcc_result
    OUTPUT_VARIABLE _ccx_gcc_archive
    OUTPUT_STRIP_TRAILING_WHITESPACE
  )
  if(NOT _ccx_gcc_result STREQUAL "0" OR
     NOT IS_ABSOLUTE "${_ccx_gcc_archive}" OR
     NOT EXISTS "${_ccx_gcc_archive}")
    message(FATAL_ERROR "Missing GCC static runtime archive: ${_archive}")
  endif()
  file(TO_CMAKE_PATH "${_ccx_gcc_archive}" _ccx_gcc_archive)
  list(APPEND _ccx_win_archives "${_ccx_gcc_archive}")
  message(STATUS "CalculiX: static GCC runtime ${_ccx_gcc_archive}")
endforeach()

# Keep this adjustment local to the full-static MinGW build. Remove
# explicit shared GCC runtime entries, but retain other implicit
# platform libraries and their ordering.
foreach(_lang IN ITEMS C Fortran)
  message(STATUS "CalculiX: ${_lang} implicit libraries before static filtering: ${CMAKE_${_lang}_IMPLICIT_LINK_LIBRARIES}")
  list(FILTER CMAKE_${_lang}_IMPLICIT_LINK_LIBRARIES EXCLUDE REGEX
    "(^|[/\\\\])(-l)?(lib)?gcc_s(_seh|_sjlj|_dw2)?(-1)?(\\\\.dll(\\\\.a)?|\\\\.a|\\\\.lib)?$")
  message(STATUS "CalculiX: ${_lang} implicit libraries after static filtering: ${CMAKE_${_lang}_IMPLICIT_LINK_LIBRARIES}")
endforeach()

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
