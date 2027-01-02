CC ?= gcc
CFLAGS ?= -O2 -Wall

all: jitter memstall

jitter: jitter.c
	$(CC) $(CFLAGS) -o $@ $<

memstall: memstall.c
	$(CC) $(CFLAGS) -o $@ $<

clean:
	rm -f jitter memstall

.PHONY: all clean
