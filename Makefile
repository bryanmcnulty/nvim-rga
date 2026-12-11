NVIM ?= nvim
DEPS ?= .deps
PLENARY_DIR ?= $(DEPS)/plenary.nvim
SNACKS_DIR ?= $(DEPS)/snacks.nvim
export PLENARY_DIR SNACKS_DIR

.PHONY: test clean

test: $(PLENARY_DIR) $(SNACKS_DIR)
	$(NVIM) --headless --noplugin -u tests/minimal_init.lua \
		-c "PlenaryBustedDirectory tests/ { minimal_init = 'tests/minimal_init.lua', sequential = true }"

$(DEPS)/%:
	git clone --depth 1 https://github.com/$(if $(filter plenary%,$*),nvim-lua,folke)/$* $@

clean:
	rm -rf $(DEPS)
