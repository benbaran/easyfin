.PHONY: demo install-hooks validate validate-release

validate:
	./Scripts/validate.sh

validate-release:
	bash ./Scripts/validate-release.sh

install-hooks:
	./Scripts/install-hooks.sh

demo:
	./Scripts/demo.sh
