/* rv32i_dpi_wrapper.c - ponte DPI-C -> rv32i_ref_model.py (interpretador Python embutido).
 * O modulo Python e procurado em $CORE_PY_PATH (ou no diretorio corrente). */
#include <Python.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static PyObject *g_mod = NULL;

static int ensure_model(void)
{
    if (g_mod) return 1;
    if (!Py_IsInitialized()) Py_Initialize();
    {
        const char *path = getenv("CORE_PY_PATH");
        PyObject *sp = PySys_GetObject("path");
        PyObject *p  = PyUnicode_FromString(path ? path : ".");
        PyList_Insert(sp, 0, p);
        Py_DECREF(p);
    }
    g_mod = PyImport_ImportModule("rv32i_ref_model");
    if (!g_mod) {
        PyErr_Print();
        fprintf(stderr, "[core_dpi] falha ao importar rv32i_ref_model (verifique CORE_PY_PATH)\n");
        return 0;
    }
    return 1;
}

static uint32_t item_u32(PyObject *tup, Py_ssize_t idx)
{
    PyObject *it = PyTuple_GetItem(tup, idx);
    return it ? (uint32_t)PyLong_AsUnsignedLongMask(it) : 0u;
}

void dpi_rv32i_reset(void)
{
    PyObject *fn, *ret;
    if (!ensure_model()) return;
    fn = PyObject_GetAttrString(g_mod, "reset");
    if (!fn) { PyErr_Print(); return; }
    ret = PyObject_CallObject(fn, NULL);
    Py_DECREF(fn);
    Py_XDECREF(ret);
}

void dpi_rv32i_step(
    uint32_t  instr,
    uint32_t  mem_rdata,
    uint32_t  irq_level,
    uint32_t *exp_pc,
    uint32_t *next_pc,
    uint32_t *rd_we,
    uint32_t *rd_addr,
    uint32_t *rd_wdata,
    uint32_t *mem_we,
    uint32_t *mem_addr,
    uint32_t *mem_be,
    uint32_t *mem_wdata,
    uint32_t *csr_we,
    uint32_t *csr_addr,
    uint32_t *csr_wdata)
{
    PyObject *fn, *args, *ret;
    if (!ensure_model()) return;
    fn = PyObject_GetAttrString(g_mod, "step");
    if (!fn) { PyErr_Print(); return; }
    args = Py_BuildValue("(III)", instr, mem_rdata, irq_level);
    ret = PyObject_CallObject(fn, args);
    Py_DECREF(fn);
    Py_DECREF(args);
    if (!ret || !PyTuple_Check(ret) || PyTuple_Size(ret) < 12) {
        PyErr_Print();
        Py_XDECREF(ret);
        return;
    }
    *exp_pc    = item_u32(ret, 0);
    *next_pc   = item_u32(ret, 1);
    *rd_we     = item_u32(ret, 2);
    *rd_addr   = item_u32(ret, 3);
    *rd_wdata  = item_u32(ret, 4);
    *mem_we    = item_u32(ret, 5);
    *mem_addr  = item_u32(ret, 6);
    *mem_be    = item_u32(ret, 7);
    *mem_wdata = item_u32(ret, 8);
    *csr_we    = item_u32(ret, 9);
    *csr_addr  = item_u32(ret, 10);
    *csr_wdata = item_u32(ret, 11);
    Py_DECREF(ret);
}

void dpi_rv32i_take_irq(
    uint32_t  epc,
    uint32_t *next_pc,
    uint32_t *exp_mcause,
    uint32_t *exp_mepc)
{
    PyObject *fn, *args, *ret;
    if (!ensure_model()) return;
    fn = PyObject_GetAttrString(g_mod, "take_irq");
    if (!fn) { PyErr_Print(); return; }
    args = Py_BuildValue("(I)", epc);
    ret = PyObject_CallObject(fn, args);
    Py_DECREF(fn);
    Py_DECREF(args);
    if (!ret || !PyTuple_Check(ret) || PyTuple_Size(ret) < 3) {
        PyErr_Print();
        Py_XDECREF(ret);
        return;
    }
    *next_pc    = item_u32(ret, 0);
    *exp_mcause = item_u32(ret, 1);
    *exp_mepc   = item_u32(ret, 2);
    Py_DECREF(ret);
}

uint32_t dpi_rv32i_get_csr(uint32_t addr)
{
    PyObject *fn, *args, *ret;
    uint32_t val = 0;
    if (!ensure_model()) return 0;
    fn = PyObject_GetAttrString(g_mod, "get_csr");
    if (!fn) { PyErr_Print(); return 0; }
    args = Py_BuildValue("(I)", addr);
    ret = PyObject_CallObject(fn, args);
    Py_DECREF(fn);
    Py_DECREF(args);
    if (!ret) { PyErr_Print(); return 0; }
    val = (uint32_t)PyLong_AsUnsignedLongMask(ret);
    Py_DECREF(ret);
    return val;
}
