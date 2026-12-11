#!/usr/bin/env python3
"""Compile and exercise the production BCM2711 helper with fake Linux MMIO."""
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
C = r'''
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>

#define __iomem
#define BIT(n) (1UL << (n))
#define EINVAL 22
#define ENODEV 19
#define ENOMEM 12
#define EBUSY 16
#define pr_err(...) ((void)0)
typedef uint32_t u32;
struct device_node { int unused; };
struct resource { unsigned long start, end; };
static struct device_node node;
static u32 regs[64], out_levels;
static unsigned long dt_size = 0xb4;
static bool machine = true, map_fails;
static int maps, unmaps, writes;
static unsigned int first_write;

static bool of_machine_is_compatible(const char *c) { return machine; }
static struct device_node *of_find_compatible_node(void *a, void *b, const char *c)
{ return &node; }
static bool of_device_is_available(struct device_node *n) { return true; }
static void of_node_put(struct device_node *n) {}
static int of_address_to_resource(struct device_node *n, int i, struct resource *r)
{ r->start = 0xfe200000; r->end = r->start + dt_size - 1; return 0; }
static unsigned long resource_size(struct resource *r) { return r->end - r->start + 1; }
static void *ioremap(unsigned long addr, unsigned long size)
{
    assert(addr == 0xfe200000 && size == 0xec);
    maps++;
    return map_fails ? NULL : regs;
}
static void iounmap(void *base) { assert(base == regs); unmaps++; }
static unsigned int offset(const void *addr)
{
    ptrdiff_t n = (const char *)addr - (const char *)regs;
    assert(n >= 0 && n < (ptrdiff_t)sizeof(regs) && n % 4 == 0);
    return (unsigned int)n;
}
static u32 readl(const void *addr)
{
    unsigned int n = offset(addr);
    assert(n != 0x1c && n != 0x28);
    return regs[n / 4];
}
static void writel(u32 v, void *addr)
{
    unsigned int n = offset(addr);
    if (writes++ == 0)
        first_write = n;
    if (n == 0x1c)
        out_levels |= v;
    else if (n == 0x28)
        out_levels &= ~v;
    else
        regs[n / 4] = v;
}

#include "common/bcm2711_gpio.h"

int main(void)
{
    struct bcm2711_gpio sseg = {0}, dot = {0}, buzzer = {0}, buttons = {0};
    const u32 buttons_mask = BIT(5) | BIT(6) | BIT(12) | BIT(13) | BIT(16) | BIT(26);
    const u32 sseg_mask = BIT(17) | BIT(27) | BIT(18);
    const u32 dot_mask = BIT(23) | BIT(24) | BIT(25);
    const u32 sseg_fsel1 = BIT(21) | BIT(24);
    const u32 sseg_fsel2 = BIT(21);
    const u32 dot_fsel2 = BIT(9) | BIT(12) | BIT(15);
    const u32 buzzer_fsel2 = BIT(6);
    const u32 unrelated_fsel2 = 4U << 27; /* GPIO29 ALT0 */
    const u32 pull0 = 0xaaaaaaaaU, pull1 = 0x55555555U;
    const u32 button_fields0 = (3U << 10) | (3U << 12) | (3U << 24) | (3U << 26);
    const u32 button_fields1 = 3U | (3U << 20);

    machine = false;
    assert(bcm2711_gpio_setup(&dot, dot_mask, true) == -ENODEV && maps == 0);
    machine = true;
    dt_size = 0x80;
    assert(bcm2711_gpio_setup(&dot, dot_mask, true) == -EINVAL && maps == 0);
    dt_size = 0x100;
    map_fails = true;
    assert(bcm2711_gpio_setup(&dot, dot_mask, true) == -ENOMEM && maps == 1);
    map_fails = false;
    dt_size = 0xb4;
    regs[0x08 / 4] = unrelated_fsel2 | (4U << 12); /* Busy GPIO24 */
    assert(bcm2711_gpio_setup(&dot, dot_mask, true) == -EBUSY);
    assert(writes == 0 && unmaps == 1 && !dot.base);
    puts("OK    BCM2711/DT guards, mapping failure, busy pin without writes");

    regs[0x08 / 4] = unrelated_fsel2;
    out_levels = ~0U;
    assert(bcm2711_gpio_setup(&sseg, sseg_mask, true) == 0);
    assert(first_write == 0x28 && (out_levels & sseg_mask) == 0);
    assert(bcm2711_gpio_setup(&dot, dot_mask, true) == 0);
    assert(bcm2711_gpio_setup(&buzzer, BIT(22), true) == 0);
    assert(regs[0x04 / 4] == sseg_fsel1);
    assert(regs[0x08 / 4] == (unrelated_fsel2 | sseg_fsel2 | dot_fsel2 | buzzer_fsel2));
    bcm2711_gpio_write(&dot, 23, true);
    bcm2711_gpio_write(&sseg, 27, true);
    bcm2711_gpio_write(&buzzer, 22, true);
    bcm2711_gpio_write(&dot, 23, false);
    assert((out_levels & (BIT(23) | BIT(27) | BIT(22))) == (BIT(27) | BIT(22)));

    regs[0xe4 / 4] = pull0;
    regs[0xe8 / 4] = pull1;
    regs[0x34 / 4] = BIT(6) | BIT(16) | BIT(29);
    assert(bcm2711_gpio_setup(&buttons, buttons_mask, false) == 0);
    assert(regs[0xe4 / 4] == ((pull0 & ~button_fields0) | BIT(10) | BIT(12) | BIT(24) | BIT(26)));
    assert(regs[0xe8 / 4] == ((pull1 & ~button_fields1) | BIT(0) | BIT(20)));
    assert((bcm2711_gpio_levels(&buttons) & buttons_mask) == (BIT(6) | BIT(16)));
    regs[0xe8 / 4] ^= BIT(8); /* An unrelated pin changed while loaded. */
    bcm2711_gpio_release(&buttons);
    assert(regs[0xe4 / 4] == pull0 && regs[0xe8 / 4] == (pull1 ^ BIT(8)));
    puts("OK    Button pull-ups across two banks, GPLEV0 read and pull restoration");

    bcm2711_gpio_release(&dot);
    assert(regs[0x08 / 4] == (unrelated_fsel2 | sseg_fsel2 | buzzer_fsel2));
    bcm2711_gpio_release(&buzzer);
    assert((out_levels & BIT(22)) == 0 && (out_levels & BIT(27)) != 0);
    bcm2711_gpio_release(&sseg);
    assert(regs[0x04 / 4] == 0 && regs[0x08 / 4] == unrelated_fsel2);
    assert((out_levels & (sseg_mask | dot_mask | BIT(22))) == 0 && unmaps == 5);
    puts("OK    Output direction, LOW initialization/release, bank-0 writes and other-pin preservation");
    return 0;
}
'''

with tempfile.TemporaryDirectory(prefix="elevator-mmio-") as directory:
    tmp = Path(directory)
    linux = tmp / "linux"
    linux.mkdir()
    for header in ("bitops", "errno", "io", "ioport", "of", "of_address", "printk", "types"):
        (linux / f"{header}.h").touch()
    source = tmp / "check.c"
    source.write_text(C)
    binary = tmp / "check"
    subprocess.run([os.environ.get("CC", "cc"), "-std=gnu11", "-Wall", "-Wextra",
                    "-Wno-unused-parameter", "-Werror", "-I", str(tmp), "-I", str(ROOT),
                    str(source), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
