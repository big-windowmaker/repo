#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# check-dependencies.sh - confere se o pacman consegue instalar cada pacote.
#
# Uso: check-dependencies.sh <saída do build-repo.sh> <servidor publicado>
#
# Resolve as dependências de cada pacote num sistema vazio, com o [big-wm]
# montado antes dos repositórios do Manjaro, da BigCommunity e do BigLinux, na
# ordem do sistema instalado. Uma dependência que ninguém oferece é erro num
# pacote novo, e num já publicado que se instala com o [big-wm] de hoje: com ela
# no ar, o pacman recusa a atualização inteira do usuário. Num que já não se
# instala é só um aviso, para não prender as correções dos outros.
#
# Precisa de rede e de root (ou fakeroot), não instala nada.
set -euo pipefail

(($# == 2)) || { echo "uso: check-dependencies.sh <diretório> <servidor publicado>" >&2; exit 1; }
repo=$(realpath "$1")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# O pacman com o [big-wm] novo ou com o publicado, cada um com o seu banco.
pacman_with() { # novo|publicado argumentos
    pacman --config "$work/$1.conf" --dbpath "$work/$1" --logfile /dev/null --noconfirm "${@:2}"
}
section() { # nome servidor
    # Sem assinatura: o contêiner não tem os chaveiros, e aqui só se leem os bancos.
    printf '\n[%s]\nSigLevel = Never\nServer = %s\n' "$1" "$2"
}
add_system() { # novo|publicado servidor
    # O $repo e o $arch são do pacman.
    # shellcheck disable=SC2016
    local biglinux='https://packages.biglinux.com.br/$repo/$arch'
    # shellcheck disable=SC2016
    local community='https://repo.communitybig.org/$repo/$arch'
    local name
    mkdir "$work/$1"
    {
        sed '/^\[core\]/,$d' /etc/pacman.conf
        section big-wm "$2"
        section biglinux-priority "$biglinux"
        for name in core extra multilib; do
            printf '\n[%s]\nInclude = /etc/pacman.d/mirrorlist\n' "$name"
        done
        section community-stable "$community"
        section community-extra "$community"
        section biglinux-stable "$biglinux"
        section biglinux-extra "$biglinux"
    } >"$work/$1.conf"
    pacman_with "$1" -Sy >/dev/null
}
add_system novo "file://$repo"

failures=0 checked=0
while read -r name version _ _ from; do
    checked=$((checked + 1))
    if ! message=$(pacman_with novo -Sp --print-format %n "big-wm/$name" 2>&1); then
        if [[ "$from" == publicado && ! -d "$work/publicado" ]]; then
            add_system publicado "$2"
        fi
        if [[ "$from" == publicado ]] \
            && ! pacman_with publicado -Sp --print-format %n "big-wm/$name" >/dev/null 2>&1; then
            printf '::warning::%s %s (já publicado): %s\n' "$name" "$version" "${message//$'\n'/ }"
        else
            printf '::error::%s %s: %s\n' "$name" "$version" "${message//$'\n'/ }"
            failures=$((failures + 1))
        fi
    fi
done < <(grep -v '^#' "$repo/big-wm.manifest")
((checked > 0)) || { echo "check-dependencies.sh: manifesto vazio" >&2; exit 1; }
((failures == 0)) || exit 1
echo "==> $checked pacote(s) conferidos"
