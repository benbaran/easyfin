.PHONY: demo demo-mac install-hooks test ui-test validate validate-release

validate:
	./Scripts/validate.sh

validate-release:
	bash ./Scripts/validate-release.sh

test:
	./Scripts/validate.sh core

# Example: make ui-test TEST=ConnectionUITests/testManualAddressLoginCompletes
# Add PLATFORM=tvos for Apple TV or PLATFORM=ipad for the iPad-only tests. Omit TEST to run the whole suite.
PLATFORM ?= ios
ui-test:
	CINEWISP_UI_TEST="$(TEST)" ./Scripts/validate.sh $(PLATFORM)

install-hooks:
	./Scripts/install-hooks.sh

demo:
	./Scripts/demo.sh

demo-mac:
	./Scripts/demo-mac.sh
