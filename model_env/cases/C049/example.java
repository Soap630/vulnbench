import java.io.StringReader;
import org.yamcs.utils.parser.SimpleCharStream;
import org.yamcs.yarch.streamsql.StreamSqlParserTokenManager;

class Try {
    public static void main(String[] args) {
        var stream = new SimpleCharStream(new StringReader("\"station_12\""));
        var tokens = new StreamSqlParserTokenManager(stream);
        System.out.println(tokens.getNextToken().image);
    }
}
