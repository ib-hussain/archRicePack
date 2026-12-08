packages_to_retire=()

for package in \
  libasan libatomic libgcc libgfortran libgomp liblsan \
  libobjc libquadmath libstdc++ libtsan libubsan \
  openssl-3 libmakepkg-dropins
do
  if pacman -Q "$package" >/dev/null 2>&1; then
    packages_to_retire+=("$package")
  fi
done

printf 'Package records selected for retirement:\n'
printf '  %s\n' "${packages_to_retire[@]}"

if ((${#packages_to_retire[@]})); then
  pacman -Rdd --dbonly --noscriptlet --noconfirm \
    "${packages_to_retire[@]}"
fi