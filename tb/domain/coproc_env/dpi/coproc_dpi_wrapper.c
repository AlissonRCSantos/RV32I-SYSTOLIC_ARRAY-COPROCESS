// Copia do coproc_dma_env/dpi (mesmo Golden Model e mesma API DPI-C da spec do coproc_env).
/* coproc_dpi_wrapper.c - ponte DPI-C -> coproc_ref_model.py (interpretador Python embutido).
 * O modulo e procurado em $COPROC_PY_PATH (ou no diretorio corrente). Erros de Python sao
 * impressos no stderr e as funcoes retornam 2 (invalido) para o scoreboard acusar. */
#include <Python.h>
#include <stdio.h>
#include <stdlib.h>

static PyObject *g_mod = NULL;

static int ensure_model(void)
{
    if (g_mod) return 1;
    if (!Py_IsInitialized()) Py_Initialize();
    {
        const char *path = getenv("COPROC_PY_PATH");
        PyObject *sp = PySys_GetObject("path");            /* referencia emprestada */
        PyObject *p  = PyUnicode_FromString(path ? path : ".");
        PyList_Insert(sp, 0, p);
        Py_DECREF(p);
    }
    g_mod = PyImport_ImportModule("coproc_ref_model");
    if (!g_mod) { PyErr_Print(); fprintf(stderr, "[coproc_dpi] falha ao importar coproc_ref_model (COPROC_PY_PATH?)\n"); return 0; }
    return 1;
}

static long call_long(const char *fn, const char *fmt, int a, int b, int c, int nargs, long on_err)
{
    PyObject *r;
    long v;
    if (!ensure_model()) return on_err;
    if      (nargs == 0) r = PyObject_CallMethod(g_mod, fn, NULL);
    else if (nargs == 1) r = PyObject_CallMethod(g_mod, fn, fmt, a);
    else if (nargs == 2) r = PyObject_CallMethod(g_mod, fn, fmt, a, b);
    else                 r = PyObject_CallMethod(g_mod, fn, fmt, a, b, c);
    if (!r) { PyErr_Print(); return on_err; }
    v = PyLong_Check(r) ? PyLong_AsLong(r) : 0;
    Py_DECREF(r);
    return v;
}

#ifdef __cplusplus
extern "C" {   /* o Verilator compila este arquivo como C++ */
#endif
void dpi_coproc_init(int array_size, int round_mode, int shift_bits)
{ (void)call_long("init", "(iii)", array_size, round_mode, shift_bits, 3, 0); }

void dpi_coproc_reset_op(void)           { (void)call_long("reset_op", NULL, 0, 0, 0, 0, 0); }
void dpi_coproc_push_a(int idx, int val) { (void)call_long("push_a", "(ii)", idx, val, 0, 2, 0); }
void dpi_coproc_push_b(int idx, int val) { (void)call_long("push_b", "(ii)", idx, val, 0, 2, 0); }
int  dpi_coproc_compute(void)            { return (int)call_long("compute", NULL, 0, 0, 0, 0, 1); }
int  dpi_coproc_check_c(int idx, int obs){ return (int)call_long("check_c", "(ii)", idx, obs, 0, 2, 2); }
int  dpi_coproc_expected(int idx)        { return (int)call_long("expected", "(i)", idx, 0, 0, 1, 0); }
#ifdef __cplusplus
}
#endif
