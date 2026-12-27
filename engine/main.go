package main

import (
	"flag"
	"fmt"
	"hog/internal/proc"
	"hog/internal/server"
	"log"
	"os"
	"text/tabwriter"
)

func main() {

	sortBy := flag.String("sort", "cpu", "sort by cpu usage or memory")
	listSize := flag.Int("n", 10, "top n list size")
	serve := flag.Bool("serve", false, "answer JSON requests on stdin instead of printing a table")
	flag.Parse()

	if *serve {
		if err := server.Serve(os.Stdin, os.Stdout); err != nil {
			log.Fatal(err)
		}
		return
	}

	if *listSize < 0 {
		fmt.Println("usage: -n can't be negative")
		return
	}

	var procs []proc.Process
	switch *sortBy {
	case proc.CpuFlag:
		fmt.Println("sorting by cpu")
	case proc.MemFlag:
		fmt.Println("sorting by memory")
	default:
		fmt.Println("usage: should be either 'cpu' or 'mem'")
		return
	}

	stats, err := proc.Stats()
	if err != nil {
		fmt.Println(err)
		return
	}
	if err = printStats(stats); err != nil {
		fmt.Println(err)
		return
	}

	procs, err = proc.List()
	if err != nil {
		fmt.Println(err)
	}

	groups := proc.Group(procs)
	proc.SortGroups(*sortBy, groups)

	printableGroups := groups[:min(*listSize, len(groups))]

	writer := tabwriter.NewWriter(os.Stdout, 0, 0, 2, ' ', tabwriter.Debug)
	_, err = fmt.Fprintln(writer, "Name\tCount\tMemoryUsage\tCPUUsage")
	if err != nil {
		fmt.Println(err)
		return
	}
	for _, group := range printableGroups {
		_, err = fmt.Fprintf(writer, "%s\t%d\t%s\t%.2f\n", group.Name, group.Count, proc.FormatBytes(group.MemoryUsage), group.CPUUsage)
		if err != nil {
			fmt.Println(err)
			return
		}
	}
	err = writer.Flush()
	if err != nil {
		fmt.Println(err)
		return
	}
}

func printStats(stats *proc.SystemStats) error {
	writer := tabwriter.NewWriter(os.Stdout, 0, 0, 2, ' ', tabwriter.Debug)
	_, _ = fmt.Fprintln(writer, "Resource\tUsage\tUsed\tFree\tTotal")
	_, _ = fmt.Fprintf(writer, "CPU\t%.1f%%\t-\t-\t-\n", stats.CPU.Percent)
	_, _ = fmt.Fprintf(writer, "RAM\t%.1f%%\t%s\t%s\t%s\n", stats.Memory.Percent, proc.FormatBytes(stats.Memory.Used), proc.FormatBytes(stats.Memory.Free), proc.FormatBytes(stats.Memory.Total))
	_, _ = fmt.Fprintf(writer, "Disk\t%.1f%%\t%s\t%s\t%s\n", stats.Disk.Percent, proc.FormatBytes(stats.Disk.Used), proc.FormatBytes(stats.Disk.Free), proc.FormatBytes(stats.Disk.Total))
	_, _ = fmt.Fprintf(writer, "Network sent\t-\t%s\t-\t-\n", proc.FormatBytes(stats.Network.BytesSent))
	_, _ = fmt.Fprintf(writer, "Network received\t-\t%s\t-\t-\n", proc.FormatBytes(stats.Network.BytesReceived))
	_, _ = fmt.Fprintln(writer)
	return writer.Flush()
}
