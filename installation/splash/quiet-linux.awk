# Arch 10_linux emits a translated status echo immediately before each
# loader command. Preserve diagnostics, recovery entries and other scripts.
/^### BEGIN .*\/10_linux ###$/ { in_linux = 1 }
/^### END .*\/10_linux ###$/ { in_linux = 0 }
{
    if ($1 == "menuentry") splash = 0
    if (in_linux && $1 == "linux") {
        splash = ($0 ~ /[[:space:]]splash([[:space:]]|$)/ && $0 ~ /[[:space:]]quiet([[:space:]]|$)/)
        if (splash) found = 1
    }
    if (pending && !(in_linux && splash && ($1 == "linux" || $1 == "initrd"))) print pending
    pending = ""
    if (in_linux && $1 == "echo" && $0 ~ /\.\.\.'[[:space:]]*$/) pending = $0
    else print
}
END {
    if (pending) print pending
    if (!found) exit 1
}
