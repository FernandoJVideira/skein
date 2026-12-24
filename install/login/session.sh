# Log in through greetd with the Quickshell greeter (skein-greeter; its colors and logo follow the
# active Skein theme)
"$SKEIN_PATH/libexec/skein-greeter" install ||
  echo "WARNING: the greeter didn't install; run skein-greeter install by hand."
