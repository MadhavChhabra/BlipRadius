package com.apiguard.cli;

import picocli.CommandLine;
import picocli.CommandLine.Command;

import java.io.PrintStream;
import java.nio.charset.StandardCharsets;

@Command(
        name = "blipradius",
        mixinStandardHelpOptions = true,
        version = "BlipRadius 0.1.0",
        description = "Finds breaking API changes and shows which consumers they affect.",
        subcommands = {DiffCommand.class, CheckCommand.class, ScanCommand.class, ImpactCommand.class,
                ReportCommand.class, InitCommand.class}
)
public final class ApiGuardCli implements Runnable {

    @Override
    public void run() {

        new CommandLine(this).usage(System.out);
    }

    public static void main(String[] args) {

        System.setOut(new PrintStream(System.out, true, StandardCharsets.UTF_8));
        int exit = new CommandLine(new ApiGuardCli()).execute(args);
        System.exit(exit);
    }
}
