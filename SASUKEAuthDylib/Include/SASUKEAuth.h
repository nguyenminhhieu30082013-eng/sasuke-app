#ifndef SASUKE_AUTH_H
#define SASUKE_AUTH_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef void (*SASUKEAuthCompletion)(int32_t success);
void SASUKEAuthSetCompletion(SASUKEAuthCompletion callback);
void SASUKEAuthStart(void);
void SASUKEAuthStop(void);
#ifdef __cplusplus
}
#endif
#endif
