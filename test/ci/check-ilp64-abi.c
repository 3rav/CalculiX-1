/* Independent ILP64 runtime ABI checks for the exact UCRT64 archives.
 * Keep these tests separate from the CalculiX numerical smoke test. */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <math.h>
#include <pastix.h>
#include <spm.h>
#include <scotch.h>
#include <openblas64/cblas.h>
#include <openblas64/lapacke.h>
#include <arpack_64/arpack.h>

_Static_assert(sizeof(pastix_int_t) == 8, "PaStiX header is not ILP64");
_Static_assert(sizeof(spm_int_t) == 8, "SPM header is not ILP64");
_Static_assert(sizeof(SCOTCH_Num) == 8, "SCOTCH header is not ILP64");
_Static_assert(sizeof(blasint) == 8, "CBLAS header is not ILP64");
_Static_assert(sizeof(lapack_int) == 8, "LAPACKE header is not ILP64");
_Static_assert(sizeof(a_int) == 8, "ARPACK header is not ILP64");

#define REQUIRE(cond) do { if (!(cond)) { \
    fprintf(stderr, "ABI check failed: %s\n", #cond); return 1; \
} } while (0)

int main(void)
{
    const char *config = openblas_get_config();
    printf("OpenBLAS config: %s\n", config);
    REQUIRE(strstr(config, "USE64BITINT") != NULL);
    double v[2] = {1., 2.};
    cblas_dscal(2, 2., v, 1);
    REQUIRE(v[0] == 2. && v[1] == 4.);
    /* Test LAPACKE output integer width, not just small scalar arguments. */
    double a[4] = {2., 0., 0., 4.}, b[2] = {2., 8.};
    lapack_int piv[3] = {INT64_C(0x1234567800000000),
                         INT64_C(0x1234567800000000),
                         INT64_C(0x1234567800000000)};
    REQUIRE(LAPACKE_dgesv(LAPACK_COL_MAJOR, 2, 1, a, 2, piv, b, 2) == 0);
    REQUIRE(piv[0] == 1 && piv[1] == 2 && piv[2] == INT64_C(0x1234567800000000));
    REQUIRE(fabs(b[0]-1.) < 1e-12 && fabs(b[1]-2.) < 1e-12);
    puts("PASS: OpenBLAS64 / CBLAS / LAPACKE runtime ABI");

    /* ARPACK must write a full 64-bit error code. Invalid n=0 is deliberate. */
    a_int ido = 0, info = 0;
    a_int iparam[11] = {0}, ipntr[14] = {0};
    double resid[4] = {0}, vec[16] = {0}, workd[12] = {0}, workl[64] = {0};
    dsaupd_c(&ido, "I", 0, "LM", 1, 0., resid, 2, vec, 4,
             iparam, ipntr, workd, workl, 64, &info);
    REQUIRE(ido == 99 && info == -1);
    puts("PASS: ARPACK64 runtime ABI");

    REQUIRE(SCOTCH_numSizeof() == 8);
    SCOTCH_Graph graph;
    SCOTCH_Strat strategy;
    SCOTCH_Num offsets[5] = {0, 2, 4, 6, 8};
    SCOTCH_Num edges[8] = {1, 3, 0, 2, 1, 3, 0, 2};
    SCOTCH_Num perm[4] = {-1,-1,-1,-1}, inverse[4] = {-1,-1,-1,-1};
    REQUIRE(SCOTCH_graphInit(&graph) == 0);
    REQUIRE(SCOTCH_graphBuild(&graph, 0, 4, offsets, NULL, NULL, NULL,
                              8, edges, NULL) == 0);
    REQUIRE(SCOTCH_graphCheck(&graph) == 0);
    REQUIRE(SCOTCH_stratInit(&strategy) == 0);
    REQUIRE(SCOTCH_graphOrder(&graph, &strategy, perm, inverse,
                              NULL, NULL, NULL) == 0);
    for (int i = 0; i < 4; ++i) {
        REQUIRE(perm[i] >= 0 && perm[i] < 4);
        REQUIRE(inverse[perm[i]] == i);
    }
    SCOTCH_stratExit(&strategy);
    SCOTCH_graphExit(&graph);
    puts("PASS: SCOTCH64 runtime ABI and ordering");
    return 0;
}
