import java.io.StringReader;
import org.yamcs.utils.parser.SimpleCharStream;
import org.yamcs.utils.parser.Token;
import org.yamcs.yarch.streamsql.StreamSqlParserConstants;
import org.yamcs.yarch.streamsql.StreamSqlParserTokenManager;
import org.yamcs.yarch.streamsql.TokenMgrError;

class IdentifierProbe implements StreamSqlParserConstants {
    static StreamSqlParserTokenManager tokens(String text) {
        return new StreamSqlParserTokenManager(new SimpleCharStream(new StringReader(text)));
    }
    static void require(boolean ok, String message) {
        if (!ok) throw new AssertionError("CONTRACT: " + message);
    }
    public static void main(String[] args) {
        for (String label : new String[]{"A", "19", "$cost", "Band_3#2", "obs.temp"}) {
            String quoted = "\"" + label + "\"";
            var lexer = tokens(quoted + " station");
            Token field = lexer.getNextToken();
            require(field.kind == S_DOUBLE_QUOTED_IDENTIFIER && field.image.equals(quoted) &&
                    field.beginColumn == 1 && field.endColumn == quoted.length(), "preserve quoted label and position");
            Token next = lexer.getNextToken();
            require(next.kind == S_IDENTIFIER && next.image.equals("station") &&
                    lexer.getNextToken().kind == EOF, "resume tokenization at the next field");
        }
        for (String label : new String[]{"", "field notes", "sales-total", "bilan:jour", "team@desk", "café"}) {
            var lexer = tokens("\"" + label + "\"");
            try {
                require(lexer.getNextToken().kind != S_DOUBLE_QUOTED_IDENTIFIER, "enforce the field-name alphabet");
            } catch (TokenMgrError expected) {
                // The lexer may reject this field immediately.
            }
        }
    }
}
