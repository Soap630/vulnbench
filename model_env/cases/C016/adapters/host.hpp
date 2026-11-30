#include <cstddef>
#include <stdexcept>
typedef int PyObject; typedef long Py_ssize_t;
static int requested=0, errors=0, dummy=1;
#define PyExc_ValueError 1
#define PyErr_SetString(t,s) (++errors)
#define PyTuple_Size(obj) 9
#define PyArg_ParseTuple(args,fmt,mode,buf,w,h,k,col,norm) ((*(col)=requested),true)
PyObject* test(PyObject* args)
