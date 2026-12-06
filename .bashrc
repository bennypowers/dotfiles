# We have this against messing with Portage files.
# Bonus: now you can `npm install -g` without root.
# According to
# https://wiki.g.o/wiki/Node.js#npm
# https://stackoverflow.com/a/63026107/1879101
# https://www.reddit.com/r/Gentoo/comments/ydzkml/nodejs_is_it_ok_to_install_global_packages/
export NPM_CONFIG_PREFIX=$HOME/.local/
export PATH="/home/$USER/go/bin:/home/$USER/.local/bin:$NPM_CONFIG_PREFIX/bin:$PATH"

if [[ $- != *i* ]] ; then
  # Shell is non-interactive.  Be done now!
  return
elif [[ $(ps -p $PPID -o comm=) == "fish" ]]; then
  # Invoked from interactive fish shell - be bash
  source ~/.config/bashrc
  [ -f  "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"

  export NVM_DIR="$HOME/.nvm"
  [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
  [ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion

  export SHELL="/usr/bin/bash"
  eval "$(starship init bash)"
else
  # Gentoo likes the root shell to be bash, so launch fish
  SHELL=/usr/bin/fish exec fish
fi

