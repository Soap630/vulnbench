package com.zaxxer.nuprocess;
import com.zaxxer.nuprocess.linux.LinProcessFactory;
public class Try {
    public static void main(String[] args) {
        var builder = new NuProcessBuilder("demo", "note.txt");
        builder.setProcessListener(new NuProcessHandler(){});
        builder.run();
        System.out.println(LinProcessFactory.events);
    }
}
