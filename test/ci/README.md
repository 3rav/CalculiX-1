# CI regression and experimental PARDISO TBB

Pushes to release-test/** run the full snapshot workflow, without publishing a release. Windows and Linux ordinary push jobs exclude these branches; macOS regression remains independent. Ordinary branch pushes cover same-repository PRs; fork PRs run regression on the PR merge ref. Release jobs are not cancelled by regression concurrency.

The supported PARDISO runtime remains MKL_THREADING_LAYER=SEQUENTIAL. Snapshot builds additionally run the staged PARDISO executable with MKL_THREADING_LAYER=TBB for LP64 and ILP64. The test checks presence of oneTBB DLLs and the analytical C3D8 result. It does not establish actual worker count, numerical coverage of large models, or performance improvement. MKL_NUM_THREADS is not a TBB concurrency limiter. Production tag builds skip the TBB experiment. All existing ABI, DLL import, pre/post-strip, checksum and packaging checks remain in place.
