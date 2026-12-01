.PHONY: all app dmg test

all: app

app:
	@/bin/bash scripts/build.sh app

dmg:
	@/bin/bash scripts/build.sh dmg

test: app
	@/bin/bash Tests/verify.sh
