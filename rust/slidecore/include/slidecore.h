#ifndef SLIDECORE_H
#define SLIDECORE_H
#include <stdint.h>
#include <stddef.h>
void slide_add_font(const uint8_t *data, size_t len);
void slide_add_alias(const char *wanted, const char *actual);
uint8_t *slide_render(const uint8_t *data, size_t len, uint32_t index, size_t *out_len);
void slide_free(uint8_t *p, size_t len);
size_t slide_last_note(uint8_t *buf, size_t cap);
#endif
