#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <getopt.h>
#include <pci/pci.h>
#include <fcntl.h>
#include <sys/mman.h>

/***********************************************************************
 *                                                                     *
 * HEIDIS Scheduler Driver                                             *
 *                                                                     *
 **********************************************************************/

#define VERSION_MAJOR 			1
#define VERSION_MINOR 			2
#define NAME 				"heidis_sched_driver"

#define MAP_SIZE			(16*1024*1024)
#define MAP_MASK			(MAP_SIZE - 1)
#define TCAM_PCIE_VENDOR_ID		0x1234
#define TCAM_PCIE_DEVICE_ID		0x1001


#define APP_INFO_OFFSET			0x00
#define PARAM_OFFSET			0x09
#define MRECN_OFFSET			0x0a
#define DROP_OFFSET				0x0b
#define COUNTERS_OFFSET			0x0c

#define AXIL_PORT_SHIFT			12
#define PORT_MIN				1
#define PORT_MAX				4

#define AXIL_REG_MASK			0x0fff
#define CUSTOM_READ_OFFSET		0x300

#define TCAM_STATE_READ_OFFSET	0x10
#define TCAM_LINE_LOAD_OFFSET	0x10
#define TCAM_LINE_READ_OFFSET	0x20
#define TCAM_ADDR_WDT			4
#define TCAM_KEY_WDT			4
#define TCAM_DATA_WDT			4
#define TCAM_DATA_MASK      	((1 << TCAM_DATA_WDT) - 1)
#define TCAM_ADDR_MASK      	((1 << TCAM_ADDR_WDT) - 1)
#define TCAM_LINE_READ_EN_MASK  (1 << (TCAM_KEY_WDT + 1))


#define AXIL_DATA_SHIFT			31
#define FIFO_SEL_WDT			(TCAM_DATA_WDT+2)	// +2 because we have 4 ports
#define PARAM_SEL_WDT			3
#define PARAM_VAL_WDT			16
#define FIFO_SEL_MASK     		((1 << FIFO_SEL_WDT) - 1)
#define PARAM_SEL_MASK    		((1 << PARAM_SEL_WDT) - 1)
#define PARAM_VAL_MASK    		((1 << PARAM_VAL_WDT) - 1)
#define FIFO_SEL_SHIFT			(31-FIFO_SEL_WDT)
#define PARAM_SEL_SHIFT			(31-FIFO_SEL_WDT-PARAM_SEL_WDT)
#define PARAM_VAL_SHIFT			(31-FIFO_SEL_WDT-PARAM_SEL_WDT-PARAM_VAL_WDT)

#define N_FIFO_PER_PORT					(1 << TCAM_DATA_WDT)
#define MRECN_RES_ID_WIDTH				2
#define MRECN_CONG_SEV_WIDTH			3
#define MRECN_WIDTH 					(1+MRECN_RES_ID_WIDTH+MRECN_CONG_SEV_WIDTH)
#define MRECN_REPORTS_PER_TRANSACTION 	(32/MRECN_WIDTH)
#define TOTAL_AXIL_MRECN_TRANSACTIONS 	(((PORT_MAX*N_FIFO_PER_PORT)/MRECN_REPORTS_PER_TRANSACTION)+1)

void * vBase = NULL;
int32_t g_bus_number = -1;

void help(void)
{
	printf("Usage %s [-h] [-v] [-a] [-x bus] [-s <port>] [-q <port>] [-p <param>] [-T <value>] [-P <param>] [-r <port>] [-R <value>]\n",NAME);
	printf("  -h, --help            	: Show help and return\n");
	printf("  -x, --bus             	: Set bus number (e.g. -x 0x1b)\n");
	printf("  -v, --version         	: Show version of the program\n");
	printf("  -a, --app-info          	: Show APP INFO\n");
	printf("  -d, --divide_throughput   	: apply throughput reduction factor in the form:\n");
	printf("                        	  -d <direction>:<value>\n");
	printf("  -l, --load_tcam       	: load a TCAM line in the form:\n");
	printf("                        	  -l <direction>:<port_number>:<addr>:<data>:<key>\n");
	printf("  -T, --set_tcam        	: set loaded lines in the form:\n");
	printf("                        	  -T <direction>:<port_number>\n");
	printf("  -q, --query_tcam      	: query a key in the TCAM in the form:\n");
	printf("                        	  -q <port_number>:<key>\n");
	printf("  -c, --clear_tcam      	: clear the TCAM in the form:\n");
	printf("                        	  -c <direction>:<port_number>\n");
	printf("  -P, --set_param       	: write a parameter value in the form:\n");
	printf("                        	  -P <direction>:<fifo_number>:<param_number>:<value> \t param numbers: 0-priority, 1-shaping_en, 2-shaping_rate, 3-drr_quantum, 4-timeout, 5-new_mrecn\n");
	printf("  -p, --get_param       	: get a parameter value in the form:\n");
	printf("                        	  -p <direction>:<fifo_number>:<param_number>\n");
	printf("  -m, --get_mrecn_report	: get MRECN report\n");
	printf("  -M, --set_mrecn_resp		: set MRECN response strategy (0 for linear, 1 for exponential) in the form:\n");
	printf("                        	  -M <type>\n");
	printf("  -n, --get_counters_report	: get pkt counters report\n");
	printf("  -N, --reset_counters		: reset pkt counters\n");
	printf("  -r, --local_reset  		: reset application block\n");
}

void pci_write_data(void * addr, uint32_t data)
{
	*((uint32_t *) addr) = data;
}

uint32_t pci_read_data(void * addr)
{
	return *((uint32_t *) addr);
}

void get_app_info(void)
{
	uint32_t offset = APP_INFO_OFFSET << AXIL_PORT_SHIFT;
	printf("APP_ID:\t\t\t 0x%x\n",pci_read_data(vBase + offset));
	offset += 4;
	printf("VER_ID:\t\t\t 0x%x\n",pci_read_data(vBase + offset));
	offset += 4;
	printf("TCAM_ADDR_WIDTH:\t %d\n",pci_read_data(vBase + offset));
	offset += 4;
	printf("TCAM_KEY_WIDTH:\t\t %d\n",pci_read_data(vBase + offset));
	offset += 4;
	printf("TCAM_DATA_WIDTH:\t %d\n",pci_read_data(vBase + offset));
	offset += 4;
	printf("TCAM_MASK_DISABLE:\t %d\n",pci_read_data(vBase + offset));
	offset += 4;
	printf("FIFO_DEPTH:\t\t %d\n",pci_read_data(vBase + offset));
	return;
}

void rate_divider_set(char * _optarg)
{
	uint32_t direction = 0;
	uint32_t value = 0;
	if (sscanf(_optarg,"%d:%d",&direction,&value) != 2 || direction > 1) {
		printf("%s:  -d, --divide_throughput <direction (0 or 1)>:<value>\n",NAME);
		exit(EXIT_FAILURE);
	}
	uint32_t offset = 0x08 + (4*direction);
	pci_write_data(vBase + offset, value);
	return;
}

void tcam_query(char * _optarg)
{
	int port = 0;
	uint32_t key = 0;
	if (sscanf(_optarg,"%d:%d",&port,&key) != 2 || port < PORT_MIN || port > PORT_MAX) {
		printf("%s:  -q, --tcam_query : port range is [%d-%d], key(%d bits)\n",NAME,PORT_MIN,PORT_MAX, TCAM_KEY_WDT);
		exit(EXIT_FAILURE);
	}
	uint32_t offset_wr = (port << AXIL_PORT_SHIFT) + TCAM_LINE_READ_OFFSET;
	uint32_t value = key + (1 << TCAM_KEY_WDT); 
	pci_write_data(vBase + offset_wr, value | TCAM_LINE_READ_EN_MASK);
	pci_write_data(vBase + offset_wr, 0);
	uint32_t offset_rd = (port << AXIL_PORT_SHIFT) + 4;
	uint32_t tcam_report = pci_read_data(vBase + offset_rd);
	uint32_t res_null = (tcam_report >> (TCAM_DATA_WDT+TCAM_ADDR_WDT)) & 0b1;
	uint32_t res_addr = (tcam_report >> (TCAM_DATA_WDT)) & TCAM_ADDR_MASK;
	uint32_t res_data = tcam_report & TCAM_DATA_MASK;
	printf("RX TCAM - Null: %d, \t Address: %d, \t Data: %d\n", res_null, res_addr, res_data);
	offset_wr = (port << AXIL_PORT_SHIFT) + (1 << (AXIL_PORT_SHIFT-1)) + TCAM_LINE_READ_OFFSET;
	pci_write_data(vBase + offset_wr, value | TCAM_LINE_READ_EN_MASK);
	pci_write_data(vBase + offset_wr, 0);
	offset_rd = (port << AXIL_PORT_SHIFT) + 8;
	tcam_report = pci_read_data(vBase + offset_rd);
	res_null = (tcam_report >> (TCAM_DATA_WDT+TCAM_ADDR_WDT)) & 0b1;
	res_addr = (tcam_report >> (TCAM_DATA_WDT)) & TCAM_ADDR_MASK;
	res_data = tcam_report & TCAM_DATA_MASK;
	printf("TX TCAM - Null: %d, \t Address: %d, \t Data: %d\n", res_null, res_addr, res_data);
	return;
}

void tcam_load(char * _optarg)
{
	uint32_t direction  = 0;
	uint32_t port  = 0;
	uint32_t addr = 0;
	uint32_t data = 0;
	uint32_t key = 0;
	if (sscanf(_optarg,"%d:%d:%d:%d:%d",&direction,&port,&addr,&data,&key) != 5 || port < PORT_MIN || port > PORT_MAX) {
		printf("%s:  -l, --load_tcam : direction (0 or 1), port range is [%d-%d], addr (%d bits), data (%d bits), key (%d bits)>\n",NAME,PORT_MIN,PORT_MAX,TCAM_ADDR_WDT,TCAM_DATA_WDT,TCAM_KEY_WDT);
		exit(EXIT_FAILURE);
	}
	uint32_t offset = (port << AXIL_PORT_SHIFT) + (direction << (AXIL_PORT_SHIFT-1));
	uint32_t value = key + (data << TCAM_KEY_WDT) + (addr << (TCAM_KEY_WDT+TCAM_DATA_WDT));
	pci_write_data(vBase + offset + TCAM_LINE_LOAD_OFFSET, value);
	pci_write_data(vBase + offset, 1);
	pci_write_data(vBase + offset + TCAM_LINE_LOAD_OFFSET, 0);
	//pci_write_data(vBase + offset, 0);
	return;
}

void tcam_set(char * _optarg)
{
	uint32_t direction  = 0;
	uint32_t port  = 0;
	if (sscanf(_optarg,"%d:%d",&direction,&port) != 2 || port < PORT_MIN || port > PORT_MAX) {
		printf("%s:  -T, --set_tcam : direction (0 or 1), port range is [%d-%d]\n",NAME,PORT_MIN,PORT_MAX);
		exit(EXIT_FAILURE);
	}
	uint32_t offset = (port << AXIL_PORT_SHIFT) + (direction << (AXIL_PORT_SHIFT-1)) + 0x8;
	pci_write_data(vBase + offset,1);
	//pci_write_data(vBase + offset,0);
	return;
}

void tcam_clear(char * _optarg)
{
	uint32_t direction  = 0;
	uint32_t port  = 0;
	if (sscanf(_optarg,"%d:%d",&direction,&port) != 2 || port < PORT_MIN || port > PORT_MAX) {
		printf("%s:  -T, --set_tcam : direction (0 or 1), port range is [%d-%d]\n",NAME,PORT_MIN,PORT_MAX);
		exit(EXIT_FAILURE);
	}
	uint32_t offset = (port << AXIL_PORT_SHIFT) + (direction << (AXIL_PORT_SHIFT-1)) + 0x4;
	pci_write_data(vBase + offset,1);
	//pci_write_data(vBase + offset,0);
	return;
}

void param_set(char * _optarg)
{
	uint32_t direction = 0;
	uint32_t fifo_number = 0;
	uint32_t param_number = 0;
	uint32_t value = 0;
	if (sscanf(_optarg,"%d:%d:%d:%d",&direction,&fifo_number,&param_number,&value) != 4 || direction > 1) {
		printf("%s:  -P, --set_param <direction (0 or 1)>:<fifo_number>:<param_number>:<value>\n",NAME);
		exit(EXIT_FAILURE);
	}
	uint32_t offset = (PARAM_OFFSET << AXIL_PORT_SHIFT) + (direction << (AXIL_PORT_SHIFT-1));
	uint32_t wr_data = (1 << AXIL_DATA_SHIFT) + ((fifo_number & FIFO_SEL_MASK) << FIFO_SEL_SHIFT) + ((param_number & PARAM_SEL_MASK) << PARAM_SEL_SHIFT) + ((value & PARAM_VAL_MASK) << PARAM_VAL_SHIFT);
	pci_write_data(vBase + offset, wr_data);
	pci_write_data(vBase + offset, 0);
	return;
}

uint32_t param_get(char * _optarg)
{
	uint32_t direction = 0;
	uint32_t fifo_number = 0;
	uint32_t param_number = 0;
	if (sscanf(_optarg,"%d:%d:%d", &direction,&fifo_number,&param_number) != 3 || direction > 1) {
		printf("%s:  -p, --get_param : <direction (0 or 1)>:<fifo_number>:<param_number>\n",NAME);
		exit(EXIT_FAILURE);
	}
	uint32_t offset = (PARAM_OFFSET << AXIL_PORT_SHIFT) + (direction << (AXIL_PORT_SHIFT-1));
	uint32_t wr_data = ((fifo_number & FIFO_SEL_MASK) << FIFO_SEL_SHIFT) + ((param_number & PARAM_SEL_MASK) << PARAM_SEL_SHIFT);
	pci_write_data(vBase + offset, wr_data);
	uint32_t rd_data = pci_read_data(vBase + offset);
	pci_write_data(vBase + offset, 0);
	return rd_data;
}

void mrecn_get()
{
	int i;
	int j;

	//printf("RX MRECN REPORT \t\t\t\t\t\t\t\t\tTX MRECN REPORT\n");
	printf("MRECN REPORT\n");

	for (i=0; i<TOTAL_AXIL_MRECN_TRANSACTIONS; i++) 
	{
		uint32_t mrecn_rx_offset = (MRECN_OFFSET << AXIL_PORT_SHIFT) + i*4;
		uint32_t mrecn_rx_report = pci_read_data(vBase + mrecn_rx_offset);
		uint32_t mrecn_tx_offset = (MRECN_OFFSET << AXIL_PORT_SHIFT) +(1 << (AXIL_PORT_SHIFT-1)) + i*4;
		uint32_t mrecn_tx_report = pci_read_data(vBase + mrecn_tx_offset);
		for (j=0; j<MRECN_REPORTS_PER_TRANSACTION; j++)
		{
			if (i*MRECN_REPORTS_PER_TRANSACTION+j >= PORT_MAX*N_FIFO_PER_PORT){
				//printf("report n %d --> exit \n", i*MRECN_REPORTS_PER_TRANSACTION+j);
				return;
			}
            int start_bit = j * MRECN_WIDTH;
            int rx_vector = (mrecn_rx_report >> start_bit) & 0x3F;
			int tx_vector = (mrecn_tx_report >> start_bit) & 0x3F;

            int rx_mrce 			= (rx_vector >> MRECN_RES_ID_WIDTH+MRECN_CONG_SEV_WIDTH) & 0b1;
            int rx_mrecn_res_id 	= (rx_vector >> MRECN_CONG_SEV_WIDTH) & 0b11;
            int rx_mrecn_cong_sev	=  rx_vector & 0b111;
			int tx_mrce 			= (tx_vector >> MRECN_RES_ID_WIDTH+MRECN_CONG_SEV_WIDTH) & 0b1;
            int tx_mrecn_res_id 	= (tx_vector >> MRECN_CONG_SEV_WIDTH) & 0b11;
            int tx_mrecn_cong_sev	=  tx_vector & 0b111;

			uint32_t rx_drop_offset = (DROP_OFFSET << AXIL_PORT_SHIFT) + (i*MRECN_REPORTS_PER_TRANSACTION+j)*4;
			uint32_t rx_drop_report = pci_read_data(vBase + rx_drop_offset);
			uint32_t tx_drop_offset = (DROP_OFFSET << AXIL_PORT_SHIFT) + (1 << (AXIL_PORT_SHIFT-1)) + (i*MRECN_REPORTS_PER_TRANSACTION+j)*4;
			uint32_t tx_drop_report = pci_read_data(vBase + tx_drop_offset);

			//printf("FIFO %d: MRCE=%d, mrecn_res_id=%d, mrecn_cong_sev=%d, pkts_dropped=%d \t\t\t"
			//		"FIFO %d: MRCE=%d, mrecn_res_id=%d, mrecn_cong_sev=%d, pkts_dropped=%d\n",
			//		i*MRECN_REPORTS_PER_TRANSACTION+j, rx_mrce, rx_mrecn_res_id, rx_mrecn_cong_sev, rx_drop_report,
			//		i*MRECN_REPORTS_PER_TRANSACTION+j, tx_mrce, tx_mrecn_res_id, tx_mrecn_cong_sev, tx_drop_report);

			printf("FIFO %d: MRCE=%d, mrecn_res_id=%d, mrecn_cong_sev=%d, pkts_dropped=%d\n",
					i*MRECN_REPORTS_PER_TRANSACTION+j, rx_mrce, rx_mrecn_res_id, rx_mrecn_cong_sev, rx_drop_report);
		}
	}
	return;
}

void mrecn_response_type_set(char * _optarg)
{
	uint32_t type = 0;
	if (sscanf(_optarg,"%d",&type) != 1 || type > 1) {
		printf("%s:  -M, --set_mrecn_resp <type (0 or 1)>\n",NAME);
		exit(EXIT_FAILURE);
	}
	uint32_t offset = (PARAM_OFFSET << AXIL_PORT_SHIFT) + (1 << (AXIL_PORT_SHIFT-2));
	pci_write_data(vBase + offset, type);
	return;
}

void counters_get()
{
	int i;

	printf("\t\t\tRX COUNTERS \t\tTX COUNTERS\n\n");
	for (i=0; i<PORT_MAX; i++) 
	{
		uint32_t offset_rx = (COUNTERS_OFFSET << AXIL_PORT_SHIFT) + (0 << 9) + i*4;
		uint32_t offset_tx = (COUNTERS_OFFSET << AXIL_PORT_SHIFT) + (1 << (AXIL_PORT_SHIFT-1)) + (0 << 9) + i*4;
		printf("PORT %d RECEIVED PKTS:\t   %d \t\t\t   %d\n", i+1,pci_read_data(vBase + offset_rx), pci_read_data(vBase + offset_tx));
	}
	printf("\n");
	for (i=0; i<PORT_MAX; i++) 
	{
		uint32_t offset_rx = (COUNTERS_OFFSET << AXIL_PORT_SHIFT) + (1 << 9) + i*4;
		uint32_t offset_tx = (COUNTERS_OFFSET << AXIL_PORT_SHIFT) + (1 << (AXIL_PORT_SHIFT-1)) + (1 << 9) + i*4;
		printf("PORT %d PARSED PKTS:\t   %d \t\t\t   %d\n", i+1,pci_read_data(vBase + offset_rx), pci_read_data(vBase + offset_tx));
	}
	printf("\n");
	for (i=0; i<PORT_MAX; i++) 
	{
		uint32_t offset_rx = (COUNTERS_OFFSET << AXIL_PORT_SHIFT) + (2 << 9) + i*4;
		uint32_t offset_tx = (COUNTERS_OFFSET << AXIL_PORT_SHIFT) + (1 << (AXIL_PORT_SHIFT-1)) + (2 << 9) + i*4;
		printf("PORT %d SCHEDULED PKTS:\t   %d \t\t\t   %d\n", i+1,pci_read_data(vBase + offset_rx), pci_read_data(vBase + offset_tx));
	}
	return;
}

void counters_reset()
{
	pci_write_data(vBase + (COUNTERS_OFFSET << AXIL_PORT_SHIFT), 0);
	return;
}

void local_reset()
{
	pci_write_data(vBase + 0x04, 1);
	return;
}

static struct option long_options[] = {
	{"help",    no_argument,       0,  'h' },
	{"version", no_argument,       0,  'v' },
	{"app-info",  no_argument,       0,  'a' },
	{"divide_throughput",  required_argument,       0,  'd' },
	{"bus", required_argument, 	0,  'x' },
	{"load_tcam", required_argument, 0,  'l' },
	{"set_tcam", required_argument, 0,  'T' },
	{"query_tcam", required_argument, 0,  'q' },
	{"clear_tcam", required_argument, 0,  'c' },
	{"set_param",required_argument, 0,  'P' },
	{"get_param",required_argument, 0,  'p' },
	{"get_mrecn_report",no_argument, 0,  'm' },
	{"set_mrecn_resp",required_argument, 0,  'M' },
	{"get_counters_report", no_argument, 0, 'n'},
	{"reset_counters", no_argument, 0, 'N'},
	{"local_reset", no_argument, 0,  'r' },
	{0,         0,                 0,  0 }
};

void parse_arg_early(int argc, char **argv)
{
	int c;
	while (1) {
		int option_index = 0;
		c = getopt_long(argc, argv, "hvamnNrx:d:q:c:p:l:T:P:M:",long_options, &option_index);
		if (c == -1)
			break;

		switch (c) {
			case 'h':
				help();
				exit(EXIT_SUCCESS);
				break;
			case 'v':
				printf("%s version %d.%d\n",NAME,VERSION_MAJOR,VERSION_MINOR);
				break;
			case 'x':
				sscanf(optarg,"%x",&g_bus_number);
				break;
			default:
				break;
		}
	}
	optind = 1;
}

void parse_arg(int argc, char **argv)
{
	int current_tcam  = 0;
	int current_param = 0;
	int c;

	while (1) {
		int option_index = 0;
		c = getopt_long(argc, argv, "hvamnNrx:d:q:c:p:l:T:P:M:",long_options, &option_index);
		if (c == -1)
			break;
		switch (c) {
			case 'a':
				get_app_info();
				break;
			case 'd':
				rate_divider_set(optarg);
				break;
			case 'q':
				tcam_query(optarg);
				break;
			case 'c':
				tcam_clear(optarg);
				break;
			case 'p':
				printf("%d\n",param_get(optarg));
				break;
			case 'm':
				mrecn_get();
				break;
			case 'M':
				mrecn_response_type_set(optarg);
				break;
		    case 'l':
				tcam_load(optarg);
				break;
			case 'T':
				tcam_set(optarg);
				break;
			case 'P':
				param_set(optarg);
				break;
			case 'n':
				counters_get();
				break;
			case 'N':
				counters_reset();
				break;
			case 'r':
				local_reset();
				break;
			default:
				break;
		}
	}
}

int pcie_init(void **vBase) {
/*** PCI initialisation usin libpci ***/

	int fd=-1;
	void *hBase = NULL;
	struct pci_access *pacc;
	struct pci_dev *dev;
	pacc = pci_alloc();
	if (pacc == NULL) { 
		fprintf(stderr,"%s: PCIe initialization\t\t[Error LIBPCI INIT]\n",__func__);
		return -1;
	}
	pci_init(pacc);
	pci_scan_bus(pacc);
	for (dev=pacc->devices; dev; dev=dev->next)
	{
		pci_fill_info(dev, PCI_FILL_IDENT | PCI_FILL_BASES | PCI_FILL_CLASS);
		if (g_bus_number > 0) {
			if ( (dev->vendor_id == TCAM_PCIE_VENDOR_ID) && (dev->device_id == TCAM_PCIE_DEVICE_ID) && (dev->bus == g_bus_number) )
			{
				hBase = (void *) dev->base_addr[2];
				break;
			}
		} else {
			if ( (dev->vendor_id == TCAM_PCIE_VENDOR_ID) && (dev->device_id == TCAM_PCIE_DEVICE_ID) )
			{
				hBase = (void *) dev->base_addr[2];
				if (hBase != NULL) {
					break;
				}
			}
		}
	}
	pci_cleanup(pacc);
	if (hBase == NULL) {
		fprintf(stderr,"%s: PCIe initialization\t\t[Error NO_PCI_DEVICE]\n",__func__);
		return -1; 
	}
	if((fd = open("/dev/mem", O_RDWR | O_SYNC)) == -1) {
		fprintf(stderr,"%s: PCIe initialization\t\t[Error /DEV/MEM]\n",__func__);
		return -1;
	};
	*vBase = mmap(0, MAP_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED,
						fd, (off_t) hBase & ~MAP_MASK);
	if(vBase == (void *) -1) {
		fprintf(stderr,"%s: PCIe initialization\t\t[Error MMAP]\n",__func__);
		return -1;
	}
	return 0;
}

int main(int argc, char **argv)
{
	int err = -1;
	parse_arg_early(argc,argv);
	err = pcie_init(&vBase);
	if (err != 0) {
		exit(EXIT_FAILURE);
	}
	parse_arg(argc,argv);
	exit(EXIT_SUCCESS);
}

