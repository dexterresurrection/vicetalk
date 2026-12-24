// Takes a UDP port on 127.0.0.1 and keeps it: holdport <port> <seconds>. For check-autopick.sh.
// Go, because a static Go program runs on every Android of the check (nc of Android 9 has no UDP, a static glibc one dies there).
package main

import (
	"fmt"
	"net"
	"os"
	"strconv"
	"time"
)

func main() {
	port, _ := strconv.Atoi(os.Args[1])
	sec, _ := strconv.Atoi(os.Args[2])
	c, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: port})
	if err != nil {
		fmt.Println(err)
		os.Exit(1)
	}
	defer c.Close()
	fmt.Println("holding", port)
	time.Sleep(time.Duration(sec) * time.Second)
}
