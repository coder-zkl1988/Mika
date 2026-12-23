#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
int32_t mika_usb_pair(const uint8_t *address, size_t count, bool create,
                      bool (*seal)(const uint8_t *, size_t));
