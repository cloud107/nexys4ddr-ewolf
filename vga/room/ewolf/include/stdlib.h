#pragma once
#include <stddef.h>
void abort(void) __attribute__((noreturn));
int abs(int);
long labs(long);
int atoi(const char *);
void *malloc(size_t);
void free(void *);
