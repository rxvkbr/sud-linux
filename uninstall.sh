#!/usr/bin/env bash
# Прибирає те, що поставив install.sh. Постанов, листів і файлів у палатах не чіпає.
#   sudo ./uninstall.sh            показує, що прибере, і питає
#   sudo ./uninstall.sh --proba    лише показує
#   sudo ./uninstall.sh --lyshyty-prohramy   програми лишити, прибрати решту
set -Eeuo pipefail
STAN=/var/lib/sud-installer
SUDSTAN=/var/lib/sud-minvaibvet
PROBA=0 TAK=0 LYSHYTY=0
kazhy() { printf '%s\n' "$*"; }
stop()  { printf 'Стоп: %s\n' "$*" >&2; exit 1; }
trap 'printf "\nСтоп: команда не спрацювала (рядок %s). Можна запустити ще раз.\n" "$LINENO" >&2' ERR
for k in "$@"; do case "$k" in
  --proba|--dry-run) PROBA=1 ;; --tak|--yes) TAK=1 ;; --lyshyty-prohramy) LYSHYTY=1 ;;
  *) stop "не знаю ключа «$k». Є: --proba, --tak, --lyshyty-prohramy" ;;
esac; done
[ "$(id -u)" -eq 0 ] || stop "потрібен sudo: sudo bash uninstall.sh"
[ -d "$STAN" ] || { kazhy "Інсталятор тут нічого не ставив, прибирати нема чого."; exit 0; }

PAKETY=() SNAPY=() FAILY=()
if [ "$LYSHYTY" = 0 ] && [ -e "$STAN/pakety" ]; then
  while IFS= read -r p; do
    case "$p" in
      snap:*) if snap list "${p#snap:}" >/dev/null 2>&1; then SNAPY+=("${p#snap:}"); fi ;;
      # Без них система чи інші програми можуть зламатися, тож лишаємо
      ca-certificates|curl|gnupg|python3|git|xdg-utils|desktop-file-utils|gnome-keyring) ;;
      *) if [ "$(dpkg-query -W -f='${db:Status-Status}' "$p" 2>/dev/null || true)" = installed ]; then PAKETY+=("$p"); fi ;;
    esac
  done < "$STAN/pakety"
fi
if [ -e "$STAN/faily" ]; then
  while IFS= read -r f; do
    if [ "$LYSHYTY" = 1 ]; then case "$f" in /etc/apt/*|/usr/share/keyrings/*) continue ;; esac; fi
    if [ -e "$f" ] || [ -L "$f" ]; then FAILY+=("$f"); fi
  done < "$STAN/faily"
fi

kazhy "СУД ЗАКРИВАЄТЬСЯ. Приберу:"
if [ ${#PAKETY[@]} -gt 0 ]; then
  VSE="$(apt-get -s remove "${PAKETY[@]}" 2>/dev/null | awk '$1=="Remv"{print $2}' | sort | tr '\n' ' ')"
  kazhy "   програми: $VSE"
fi
[ ${#SNAPY[@]} -eq 0 ] || kazhy "   snap: ${SNAPY[*]} (його пошта лишається у знімку snap)"
[ ${#FAILY[@]} -eq 0 ] || printf '   %s\n' "${FAILY[@]}"
kazhy "   порожні палати в /srv/minvaibvet і їхні групи"
kazhy "Лишу: постанови в ~/sud-minvaibvet, пошту, усе, що лежить у палатах, твої входи й налаштування."
[ "$PROBA" = 0 ] || { kazhy "Це була проба, нічого не змінено."; exit 0; }
if [ "$TAK" = 0 ]; then
  printf 'Прибираємо? Напиши «так»: '; read -r v || v=""
  case "$v" in так|Так|ТАК|т|y|Y|yes) ;; *) kazhy "Нічого не змінено."; exit 0 ;; esac
fi

# Браузер за замовчуванням повертаємо, лише якщо він досі той, який поставив суд
KHTO="${SUDO_USER:-}"
if [ -s "$STAN/brauzer" ] && [ -n "$KHTO" ] && [ "$KHTO" != root ]; then
  DIM="$(getent passwd "$KHTO" | cut -d: -f6)"
  buv="$(cat "$STAN/brauzer")"
  iak_ty() { runuser -u "$KHTO" -- env HOME="$DIM" USER="$KHTO" "$@"; }
  if [ "$(iak_ty xdg-mime query default x-scheme-handler/https 2>/dev/null || true)" = microsoft-edge.desktop ]; then
    if [ "$buv" != nema ]; then
      iak_ty xdg-mime default "$buv" x-scheme-handler/http x-scheme-handler/https text/html || true
    elif iak_ty test -f "$DIM/.config/mimeapps.list"; then
      iak_ty sed -i '/=microsoft-edge\.desktop;\{0,1\}$/d' "$DIM/.config/mimeapps.list"
    fi
  fi
fi
if grep -qs '^# >>> суд: опонент Google$' /etc/hosts; then
  T="$(mktemp)"; sed '/^# >>> суд: опонент Google$/,/^# <<< суд: опонент Google$/d' /etc/hosts > "$T"
  cat "$T" > /etc/hosts; rm -f -- "$T"
fi
if [ ${#PAKETY[@]} -gt 0 ]; then DEBIAN_FRONTEND=noninteractive apt-get remove -y -q "${PAKETY[@]}"; fi
for s in "${SNAPY[@]}"; do snap remove "$s"; done

# Палати: теку прибираємо, лише якщо вона порожня, а групу, лише якщо тека зникла
for t in /srv/minvaibvet/[0-9]*-*; do
  [ -d "$t" ] || continue
  g="$(stat -c %G "$t")"
  if rmdir -- "$t" 2>/dev/null; then
    case "$g" in palata-*) groupdel "$g" || true ;; esac
  else kazhy "   $t не порожня, лишаю разом із групою $g"; fi
done
if rmdir /srv/minvaibvet 2>/dev/null; then rm -rf -- "$SUDSTAN"; fi
rm -f -- /etc/sud-minvaibvet/sklad.conf.poperednii
for f in "${FAILY[@]}"; do rm -f -- "$f"; done
rmdir /etc/sud-minvaibvet /etc/firefox/policies /etc/firefox 2>/dev/null || true
if [ "$LYSHYTY" = 1 ]; then rm -f -- "$STAN/brauzer" "$STAN/brauzer-hotovo"; else rm -rf -- "$STAN"; fi
command -v update-desktop-database >/dev/null && update-desktop-database -q /usr/share/applications || true
kazhy "Готово. Зайве, що тягнулося за програмами, прибере: sudo apt autoremove"
