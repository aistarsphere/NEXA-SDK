#include "ort_shim.h"

#include <onnxruntime_c_api.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct ort_model {
    OrtSession *session;
    char *input_name;
    char *output_name;
};

static const OrtApi *g_api;
static OrtEnv *g_env;
static pthread_once_t g_once = PTHREAD_ONCE_INIT;

static void init_env(void) {
    const OrtApiBase *base = OrtGetApiBase();
    if (!base) return;
    g_api = base->GetApi(ORT_API_VERSION);
    if (!g_api) return;
    if (g_api->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "ameer_wake", &g_env) != NULL) g_env = NULL;
}

/// Releases a status that only matters as a hint (thread counts etc.).
static void ignore(OrtStatus *status) {
    if (status) g_api->ReleaseStatus(status);
}

static int fail(OrtStatus *status, char *err, size_t err_len) {
    if (err && err_len) {
        snprintf(err, err_len, "%s", status ? g_api->GetErrorMessage(status) : "onnxruntime unavailable");
    }
    if (status) g_api->ReleaseStatus(status);
    return -1;
}

ort_model *ort_model_load(const void *bytes, size_t length, char *err, size_t err_len) {
    pthread_once(&g_once, init_env);
    if (!g_api || !g_env) {
        if (err && err_len) snprintf(err, err_len, "onnxruntime API %d unavailable", ORT_API_VERSION);
        return NULL;
    }
    OrtSessionOptions *opts = NULL;
    OrtStatus *s = g_api->CreateSessionOptions(&opts);
    if (s) { fail(s, err, err_len); return NULL; }
    ignore(g_api->SetIntraOpNumThreads(opts, 1));
    ignore(g_api->SetInterOpNumThreads(opts, 1));
    ignore(g_api->SetSessionGraphOptimizationLevel(opts, ORT_ENABLE_ALL));

    ort_model *m = calloc(1, sizeof *m);
    s = g_api->CreateSessionFromArray(g_env, bytes, length, opts, &m->session);
    g_api->ReleaseSessionOptions(opts);
    if (s) { fail(s, err, err_len); free(m); return NULL; }

    OrtAllocator *alloc = NULL;
    if ((s = g_api->GetAllocatorWithDefaultOptions(&alloc))) goto bad;
    char *name = NULL;
    if ((s = g_api->SessionGetInputName(m->session, 0, alloc, &name))) goto bad;
    m->input_name = strdup(name);
    alloc->Free(alloc, name);
    if ((s = g_api->SessionGetOutputName(m->session, 0, alloc, &name))) goto bad;
    m->output_name = strdup(name);
    alloc->Free(alloc, name);
    return m;
bad:
    fail(s, err, err_len);
    ort_model_free(m);
    return NULL;
}

int ort_model_run(ort_model *m, const float *input, const int64_t *shape, size_t rank,
                  float *out, size_t out_capacity, size_t *out_count, char *err, size_t err_len) {
    size_t n = 1;
    for (size_t i = 0; i < rank; i++) n *= (size_t)shape[i];
    OrtMemoryInfo *mem = NULL;
    OrtStatus *s = g_api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &mem);
    if (s) return fail(s, err, err_len);
    OrtValue *in = NULL, *outv = NULL;
    s = g_api->CreateTensorWithDataAsOrtValue(mem, (void *)input, n * sizeof(float), shape, rank,
                                              ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &in);
    g_api->ReleaseMemoryInfo(mem);
    if (s) return fail(s, err, err_len);
    const char *in_names[] = {m->input_name};
    const char *out_names[] = {m->output_name};
    s = g_api->Run(m->session, NULL, in_names, (const OrtValue *const *)&in, 1, out_names, 1, &outv);
    g_api->ReleaseValue(in);
    if (s) return fail(s, err, err_len);

    OrtTensorTypeAndShapeInfo *info = NULL;
    size_t count = 0;
    float *data = NULL;
    if ((s = g_api->GetTensorTypeAndShape(outv, &info))) goto bad;
    s = g_api->GetTensorShapeElementCount(info, &count);
    g_api->ReleaseTensorTypeAndShapeInfo(info);
    if (s) goto bad;
    if ((s = g_api->GetTensorMutableData(outv, (void **)&data))) goto bad;
    *out_count = count;
    memcpy(out, data, (count < out_capacity ? count : out_capacity) * sizeof(float));
    g_api->ReleaseValue(outv);
    return 0;
bad:
    g_api->ReleaseValue(outv);
    return fail(s, err, err_len);
}

void ort_model_free(ort_model *m) {
    if (!m) return;
    if (m->session) g_api->ReleaseSession(m->session);
    free(m->input_name);
    free(m->output_name);
    free(m);
}
