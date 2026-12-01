LuaState::~LuaState()
{
    if (L) {
        lua_close(L);
        L = Q_NULLPTR;
    }
}
