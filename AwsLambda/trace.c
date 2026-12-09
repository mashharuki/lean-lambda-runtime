#include <lean/lean.h>
extern int setenv(const char *, const char *, int);
extern int unsetenv(const char *);

/* Handlers and their child processes see the trace for this invocation. */
LEAN_EXPORT lean_obj_res lambda_update_trace(b_lean_obj_arg trace) {
    const char *value = lean_string_cstr(trace);
    int rc = *value ? setenv("_X_AMZN_TRACE_ID", value, 1) : unsetenv("_X_AMZN_TRACE_ID");
    return lean_io_result_mk_ok(lean_box(rc == 0));
}
