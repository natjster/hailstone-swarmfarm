local act_mod = require("lib.act")
local fakes = require("fakes")

local M = {}

function M.chat_and_other_verbs_are_refused(T)
    for _, line in ipairs({ "/say hi", "/tell bob hi", "/ooc x", "/shout x", "/gu x", "/g x", "/rs x", "/lua run x",
        "/macro x", "/exit", "/camp", "/quit", "say hi", "" }) do
        T.yes(act_mod.check(line), "refused: " .. line)
    end
end

function M.no_second_command(T)
    T.yes(act_mod.check("/target id 5 /say hi"))
    T.yes(act_mod.check("/cast 1\n/say hi"))
    T.yes(act_mod.check("/nav id ${Target.ID}"))
end

function M.allowed_lines(T)
    for _, line in ipairs({ "/nav stop", "/nav id 5 distance=15", "/nav locxyz 1.0 -2.0 3.0", "/target id 7", "/cast 3",
        "/melody 1 2 3", "/stopsong", "/useitem 23 4", "/attack on", "/bandolier activate Burn", "/pet hold on", "/sit",
        "/stand" }) do
        T.eq(act_mod.check(line), nil, line)
    end
end

function M.methods_send_through_the_gate(T)
    local a, sent, used = fakes.act()
    a:nav_to_spawn(12, 15)
    a:nav_to_loc(1, 2, 3)
    a:cast_gem(4)
    a:use("aa", "Doppelganger")
    a:use_item(23, 2)
    a:melody("1 2")
    T.eq(sent[1], "/nav id 12 distance=15")
    T.eq(sent[2], "/nav locxyz 1.0 2.0 3.0")
    T.eq(sent[3], "/cast 4")
    T.eq(sent[4], "/useitem 23 2")
    T.eq(sent[5], "/melody 1 2")
    T.eq(used[1], "aa:Doppelganger")
end

function M.bad_arguments_send_nothing(T)
    local a, sent, used = fakes.act()
    T.no(a:cast_gem(99))
    T.no(a:melody("1; /say hi"))
    T.no(a:bandolier("Burn /say hi"))
    T.no(a:use("skill", "Kick"))
    T.no(a:target("x"))
    T.eq(#sent, 0)
    T.eq(#used, 0)
    T.eq(a.refused, 1) -- the bandolier line reached the gate and was refused there
end

function M.dry_run_sends_nothing(T)
    local a, sent, used = fakes.act()
    a.dry = true
    T.yes(a:nav_to_spawn(5, 15))
    T.yes(a:use("aa", "Puretone"))
    T.eq(#sent, 0)
    T.eq(#used, 0)
    T.eq(#a.recent, 2)
    T.yes(a.recent[1].dry)
end

function M.default_send_is_mq_cmd(T)
    local a = act_mod.new()
    a:sit()
    T.eq(fakes.mq.sent[1], "/sit")
end

return M
