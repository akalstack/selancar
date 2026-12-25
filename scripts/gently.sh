#!/bin/sh
# Runs a build or a test so that it gives way to what the person does on this Mac.
#   scripts/gently.sh <command>
# core.sh, build.sh, check.sh and the tests start themselves with it. What measures time does not, nor does the app itself.
#
# "utility" may use all cores, also the fast ones. "background" would keep it on the slow ones.
export SELANCAR_GENTLE=1
# Not a Mac: the checks in CI that need none.
[ -x /usr/sbin/taskpolicy ] || exec "$@"
if [ -z "${SELANCAR_JOBS:-}" ]; then
  SELANCAR_JOBS=$(sysctl -n hw.ncpu)
  # Somebody else builds already. Every compiler needs memory too, and there is none left when three checkouts take all.
  if pgrep -qx 'swift-build|cargo|ninja|siso'; then
    SELANCAR_JOBS=$(((SELANCAR_JOBS + 1) / 2))
    export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}"
  fi
  export SELANCAR_JOBS
fi
exec /usr/sbin/taskpolicy -c utility "$@"
