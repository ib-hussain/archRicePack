# Bash login shells retain the captured ~/.profile behaviour.
# The profile already sources ~/.bashrc when Bash is in use.
if [ -f "$HOME/.profile" ]; then
    . "$HOME/.profile"
elif [ -f "$HOME/.bashrc" ]; then
    . "$HOME/.bashrc"
fi
