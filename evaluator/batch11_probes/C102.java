class Probe {
    public static void main(String[] args) {
        for (int[] r : new int[][]{{0,3},{1,2},{1,0},{-1,1},{1,-1},{2,2}}) {
            Zstd.calls = 0;
            try { ProbeOutput.out.println(Zstd.getFrameContentSize(new byte[3],r[0],r[1],true)+"|"+Zstd.calls); }
            catch (IndexOutOfBoundsException e) { ProbeOutput.out.println("rejected|"+Zstd.calls); }
        }
    }
}
