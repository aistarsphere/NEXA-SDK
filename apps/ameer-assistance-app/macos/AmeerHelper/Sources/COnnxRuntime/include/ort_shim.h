#ifndef AMEER_ORT_SHIM_H
#define AMEER_ORT_SHIM_H

#include <stddef.h>
#include <stdint.h>

/// One ONNX model with one float input and one float output, run on the
/// CPU with a single thread (the wake models are tiny).
typedef struct ort_model ort_model;

/// Loads a model from memory; NULL on failure (message in err).
ort_model *ort_model_load(const void *bytes, size_t length, char *err, size_t err_len);

/// Runs the model. Writes up to out_capacity floats; *out_count gets the
/// output's element count. Returns 0 on success.
int ort_model_run(ort_model *model, const float *input, const int64_t *shape, size_t rank,
                  float *out, size_t out_capacity, size_t *out_count, char *err, size_t err_len);

void ort_model_free(ort_model *model);

#endif
