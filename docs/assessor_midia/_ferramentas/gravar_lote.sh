#!/bin/bash
# Grava vários roteiros em sequência; segue em frente se um falhar. Uso: bash gravar_lote.sh chave1 chave2 ...
cd "$(dirname "$0")"
for k in "$@"; do
  echo "=== $k"
  PYTHONIOENCODING=utf-8 timeout 900 python gravar_real_wisdom.py ../roteiros_reais/$k.json > ../real/_log_$k.txt 2>&1
  tail -2 ../real/_log_$k.txt | grep -E "^ok|Error|não achei" || tail -1 ../real/_log_$k.txt
done
echo FIM
