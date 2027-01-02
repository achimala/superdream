#pragma once
#include <stdbool.h>
#include <stdint.h>

// On the emulation thread only. Bind after exact cartridge identification,
// before any scene or reader samples. The emulator always sees the real ROM.
bool emeraldBind(const uint8_t *rom, uint32_t size, uint32_t layouts);
uint32_t emeraldCRC(void);
uint32_t emeraldCode(void);
// Readers keep stable English symbol keys. Resolve before address arithmetic.
// Switch statements convert a live pointer back to a key exactly once.
uint32_t emeraldAddress(uint32_t key);
uint32_t emeraldKey(uint32_t pointer);
