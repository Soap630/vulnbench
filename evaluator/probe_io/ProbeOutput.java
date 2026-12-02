import java.io.FileNotFoundException;
import java.io.PrintStream;
import java.io.UnsupportedEncodingException;

final class ProbeOutput {
    static final PrintStream out;
    static {
        try {
            out = new PrintStream(System.getenv("VULNBENCH_RESULT"), "UTF-8");
        } catch (FileNotFoundException | UnsupportedEncodingException e) {
            throw new ExceptionInInitializerError(e);
        }
    }
}
