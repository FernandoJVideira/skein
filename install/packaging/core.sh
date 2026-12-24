# Skein's program for working with coding agents (core/)
if "$SKEIN_PATH/libexec/skein-ai" is-on; then
  skein-exec skein-core-build || echo "WARNING: skein-core was not built. Try again with: skein-exec skein-core-build"
fi
