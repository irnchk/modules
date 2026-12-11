#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
files=("$ROOT"/*/driver/*.c)
status=0
for src in "${files[@]}"; do
    mod="${src#"$ROOT/"}"
    if grep -nE '(<linux/gpio[./]|gpiod_[[:alnum:]_]+|wiringPi[[:alnum:]_]*|gpio_(request|free|direction|get_value|set_value)[[:alnum:]_]*)' "$src"; then
        printf 'FAIL  %s: 간접 GPIO API 사용\n' "$mod"
        status=1
    elif ! grep -Fq 'bcm2711_gpio_setup(' "$src" || ! grep -Fq 'bcm2711_gpio_release(' "$src"; then
        printf 'FAIL  %s: BCM2711 MMIO 초기화 또는 정리 누락\n' "$mod"
        status=1
    else
        printf 'OK    %s: BCM2711 MMIO\n' "$mod"
    fi
done
header="$ROOT/common/bcm2711_gpio.h"
if [ ! -f "$header" ] || ! grep -Fq 'ioremap(' "$header" ||
   ! grep -Fq 'readl(' "$header" || ! grep -Fq 'writel(' "$header"; then
    printf 'FAIL  BCM2711 레지스터 매핑 또는 접근 누락\n'
    status=1
fi
exit "$status"
