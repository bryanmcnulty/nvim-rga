NVIM ?= nvim

.PHONY: test clean

# tests/minimal_init.lua clones plenary and snacks into .deps/ when missing
# (override with PLENARY_DIR / SNACKS_DIR), so this is also the command to run without make.
test:
	$(NVIM) --headless --noplugin -u tests/minimal_init.lua \
		-c "PlenaryBustedDirectory tests/ { minimal_init = 'tests/minimal_init.lua', sequential = true }"

clean:
	rm -rf .deps
