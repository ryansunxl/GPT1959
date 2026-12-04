*> tokenizer-fd.cpy : FD and record for the Vocab_File (TOK-).
*>
*> PLACEMENT: COPY this in the FILE SECTION, BEFORE COPY "loader-ws.cpy",
*> because loader-ws.cpy opens WORKING-STORAGE SECTION itself. Example:
*>     FILE SECTION.
*>     COPY "tokenizer-fd.cpy".
*>     COPY "loader-ws.cpy".
*>     COPY "tokenizer-ws.cpy".
*> Each record is one "word<TAB>id" line of data/vocab.txt.
FD  TOK-VOCAB-FILE.
01  TOK-VOCAB-REC        PIC X(80).
