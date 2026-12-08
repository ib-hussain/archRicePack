printf '\n--- System and chroot ---\n'
cat /etc/os-release
findmnt /
printf '\n--- Relevant installed packages ---\n'
pacman -Q | grep -E '^(gcc-libs|libgcc|libstdc\+\+|libasan|libatomic|libgfortran|libgomp|liblsan|libobjc|libquadmath|libtsan|libubsan|openssl|openssl-3|pacman|libmakepkg-dropins|linux-firmware[^ ]*) '
printf '\n--- Package dependency consistency ---\n'
pacman -Dk
printf '\n--- Runtime file ownership ---\n'
pacman -Qo /usr/lib/libgcc_s.so.1 /usr/lib/libstdc++.so.6 /usr/lib/libcrypto.so.3 /usr/share/makepkg/reproducible/python.sh
