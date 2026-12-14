TARGET         = heidis
.PHONY: all
all: $(TARGET)
CFLAGS  += -fPIC -g
LDFLAGS += -shared -Wl,-soname,$(LIB_NAME).${SONAME_VERSION}
LIB_DEPENDENCIES = -lpci
$(TARGET): corundum_pcie_heidis_nic_switch.c 
	$(CC) $(CFLAGS) $^ -o $@ $(LIB_DEPENDENCIES)
.PHONY: clean
clean:
	$(RM) ${TARGET}
