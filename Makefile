.PHONY: demo install-hooks validate validate-release

validate:
	# Match the Xcode tool environment inherited by macOS Git hooks.
	xcrun bash ./Scripts/validate-local.sh fresh

validate-release:
	bash ./Scripts/validate-release.sh

install-hooks:
	./Scripts/install-hooks.sh

demo:
	./Scripts/demo.sh
