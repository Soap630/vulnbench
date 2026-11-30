from component import source


def generate(root, platform):
    pkg = "package com.zaxxer.nuprocess;\n"
    args = "(java.util.List<String> args,String[] env,NuProcessHandler listener,java.nio.file.Path cwd)"
    create = "NuProcess createProcess" + args
    run = "void runProcess" + args
    files = {"NuProcessBuilder.java": source(root, "NuProcessBuilder.java")}
    for name in ["NuProcessHandler", "NuProcess"]:
        files[name + ".java"] = pkg + "public interface " + name + "{}"
    files["NuProcessFactory.java"] = (
        pkg + "public interface NuProcessFactory {" + create + ";" + run + ";}"
    )
    files["LinProcessFactory.java"] = (
        "package com.zaxxer.nuprocess.linux; import com.zaxxer.nuprocess.*;"
        + (
            "public class LinProcessFactory implements NuProcessFactory { static String commandText(java.util.List<String> args){return args.toString();} public static java.util.List<String> events = new java.util.ArrayList<>();"
            "public "
            + create
            + "{events.add(commandText(args));return null;} public "
            + run
            + "{events.add(commandText(args));}}"
        )
    )
    return files
