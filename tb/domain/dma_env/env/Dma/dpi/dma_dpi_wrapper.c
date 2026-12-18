#define PY_SSIZE_T_CLEAN
#include <Python.h>
#include <stdio.h>
#include <string.h>

static PyObject *g_mod = NULL;
static char g_msg[256];

static void ensure_init(void) {
  if (g_mod != NULL) return;
  Py_Initialize();
  PyRun_SimpleString("import sys, os; sys.path.insert(0, os.environ.get('DMA_DPI_DIR', '.'))");
  g_mod = PyImport_ImportModule("dma_ref_model");
  if (!g_mod) {
    PyErr_Print();
    fprintf(stderr, "[DMA_DPI] Falha ao importar dma_ref_model.py\n");
  }
}

static int call_int_args(const char *fn, PyObject *args) {
  ensure_init();
  if (!g_mod) return -1;
  PyObject *f = PyObject_GetAttrString(g_mod, fn);
  if (!f) { Py_XDECREF(args); return -1; }
  PyObject *ret = PyObject_CallObject(f, args);
  Py_DECREF(f);
  Py_DECREF(args);
  if (!ret) { PyErr_Print(); return -1; }
  int val = (ret == Py_None) ? 0 : (int)PyLong_AsLong(ret);
  Py_DECREF(ret);
  return val;
}

void dpi_dma_reset(void) { call_int_args("reset", PyTuple_New(0)); }

void dpi_dma_configure(int mem_addr, int axi_addr, int xfer_len, int dir, int axi_inc) {
  PyObject *args = Py_BuildValue("(IIIII)", (unsigned)mem_addr, (unsigned)axi_addr,
                                 (unsigned)xfer_len, (unsigned)dir, (unsigned)axi_inc);
  call_int_args("configure", args);
}

int dpi_dma_step_mem_read(int addr, int data) {
  return call_int_args("step_mem_read", Py_BuildValue("(II)", (unsigned)addr, (unsigned)data));
}

int dpi_dma_step_axi_write(int addr, int data) {
  return call_int_args("step_axi_write", Py_BuildValue("(II)", (unsigned)addr, (unsigned)data));
}

int dpi_dma_step_axi_read(int addr, int data) {
  return call_int_args("step_axi_read", Py_BuildValue("(II)", (unsigned)addr, (unsigned)data));
}

int dpi_dma_step_mem_write(int addr, int data) {
  return call_int_args("step_mem_write", Py_BuildValue("(II)", (unsigned)addr, (unsigned)data));
}

void dpi_dma_axi_error(void) { call_int_args("axi_error", PyTuple_New(0)); }
int  dpi_dma_is_complete(void) { return call_int_args("is_complete", PyTuple_New(0)); }
int  dpi_dma_count(void) { return call_int_args("count", PyTuple_New(0)); }

int dpi_dma_check_status(int status_obs, int xfer_cnt_obs) {
  return call_int_args("check_status", Py_BuildValue("(II)", (unsigned)status_obs, (unsigned)xfer_cnt_obs));
}

const char *dpi_dma_describe(void) {
  ensure_init();
  g_msg[0] = '\0';
  if (!g_mod) return "modelo Python nao carregado";
  PyObject *ret = PyObject_CallMethod(g_mod, "describe", NULL);
  if (ret && PyUnicode_Check(ret)) {
    const char *s = PyUnicode_AsUTF8(ret);
    if (s) strncpy(g_msg, s, sizeof(g_msg) - 1);
  }
  Py_XDECREF(ret);
  return g_msg;
}
