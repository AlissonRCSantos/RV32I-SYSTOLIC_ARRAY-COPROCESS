/* soc_dpi_wrapper.c - ponte DPI-C -> soc_ref_model.py (interpretador Python embutido).
 * O modulo Python e procurado em $SOC_PY_PATH (ou no diretorio corrente). */
#include <Python.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>

static PyObject *g_mod = NULL;

static int ensure_model(void)
{
    if (g_mod) return 1;
    if (!Py_IsInitialized()) Py_Initialize();
    {
        const char *path = getenv("SOC_PY_PATH");
        PyObject *sp = PySys_GetObject("path");
        PyObject *p  = PyUnicode_FromString(path ? path : ".");
        PyList_Insert(sp, 0, p);
        Py_DECREF(p);
    }
    g_mod = PyImport_ImportModule("soc_ref_model");
    if (!g_mod) {
        PyErr_Print();
        fprintf(stderr, "[soc_dpi] falha ao importar soc_ref_model (verifique SOC_PY_PATH)\n");
        return 0;
    }
    return 1;
}

static long call_py(const char *fn, long on_err, const char *fmt, ...)
{
    PyObject *func, *args, *ret;
    long v;
    va_list ap;

    if (!ensure_model()) return on_err;

    if (fmt == NULL) {
        args = PyTuple_New(0);
    } else {
        va_start(ap, fmt);
        args = Py_VaBuildValue(fmt, ap);
        va_end(ap);
    }
    if (!args) { PyErr_Print(); return on_err; }

    func = PyObject_GetAttrString(g_mod, fn);
    if (!func) { PyErr_Print(); Py_DECREF(args); return on_err; }
    ret = PyObject_CallObject(func, args);
    Py_DECREF(func);
    Py_DECREF(args);
    if (!ret) { PyErr_Print(); return on_err; }
    v = PyLong_Check(ret) ? PyLong_AsLong(ret) : 0;
    Py_DECREF(ret);
    return v;
}

void dpi_soc_reset(void)
{
    (void)call_py("reset", 0, NULL);
}

void dpi_soc_set_a(int idx, int val)
{
    (void)call_py("set_a", 0, "(ii)", idx, val);
}

void dpi_soc_set_b(int idx, int val)
{
    (void)call_py("set_b", 0, "(ii)", idx, val);
}

int dpi_soc_compute(int n, int round_mode, int shift_bits)
{
    return (int)call_py("compute", 1, "(iii)", n, round_mode, shift_bits);
}

int dpi_soc_get_c(int idx)
{
    return (int)call_py("get_c", 0, "(i)", idx);
}
