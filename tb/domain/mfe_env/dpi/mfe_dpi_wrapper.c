/* mfe_dpi_wrapper.c - ponte DPI-C -> mfe_ref_model.py (interpretador Python embutido).
 * O modulo Python e procurado em $MFE_PY_PATH (ou no diretorio corrente). */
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
        const char *path = getenv("MFE_PY_PATH");
        PyObject *sp = PySys_GetObject("path");
        PyObject *p  = PyUnicode_FromString(path ? path : ".");
        PyList_Insert(sp, 0, p);
        Py_DECREF(p);
    }
    g_mod = PyImport_ImportModule("mfe_ref_model");
    if (!g_mod) {
        PyErr_Print();
        fprintf(stderr, "[mfe_dpi] falha ao importar mfe_ref_model (verifique MFE_PY_PATH)\n");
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

void dpi_mfe_reset(void)
{
    (void)call_py("reset", 0, NULL);
}

int dpi_mfe_decode_addr(int addr)
{
    return (int)call_py("decode_addr", 2, "(I)", (unsigned int)addr);
}

int dpi_mfe_check_arbiter(
    int core_req, int core_we, int core_addr,
    int dma_req,  int dma_we,  int dma_addr,
    int core_ready_obs, int dma_ready_obs)
{
    return (int)call_py(
        "check_arbiter", 3, "(iiIiiIii)",
        core_req, core_we, (unsigned int)core_addr,
        dma_req,  dma_we,  (unsigned int)dma_addr,
        core_ready_obs, dma_ready_obs);
}

void dpi_mfe_mem_write(int port, int addr, int be, int wdata)
{
    (void)call_py("mem_write", 0, "(iIiI)",
                  port, (unsigned int)addr, be, (unsigned int)wdata);
}

int dpi_mfe_mem_read(int port, int addr, int rdata_obs)
{
    return (int)call_py("mem_read", 2, "(iII)",
                        port, (unsigned int)addr, (unsigned int)rdata_obs);
}

int dpi_mfe_mem_peek(int addr)
{
    return (int)call_py("mem_peek", 0, "(I)", (unsigned int)addr);
}

int dpi_mfe_check_coproc_mmio(int we, int addr, int be, int wdata, int rdata_obs)
{
    return (int)call_py(
        "check_coproc_mmio", 2, "(iIiII)",
        we, (unsigned int)addr, be, (unsigned int)wdata, (unsigned int)rdata_obs);
}

int dpi_mfe_mmio_peek(int addr)
{
    return (int)call_py("mmio_peek", 0, "(I)", (unsigned int)addr);
}
