#pragma once
#include <stddef.h>
void *memset(void *, int, size_t);
void *memcpy(void *, const void *, size_t);
int memcmp(const void *, const void *, size_t);
char *strcpy(char *, const char *);
char *strcat(char *, const char *);
size_t strlen(const char *);
int strncmp(const char *, const char *, size_t);
