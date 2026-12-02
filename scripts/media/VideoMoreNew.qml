// Chapter "new": what 1.5 adds. Settings › Features (every extra is a switch, with its "Direct chats only" and
// "(beta)" marks), the AI reading a file of the chat's folder and writing one after you allow it, buttons under a reply
// (clickable answers), a chart in a reply, a side chat, and "Reset this page to defaults". Everything through
// the widget's own buttons; the replies come from scripts/media/mock_openai.py (tool_call, answered_tool).
// Captions in scripts/media/video_new.py. The features turned on here are put back by VideoMore.run.
// dev-media.sh finds the flows by these calls' names:
//   kit.record("new-features"  kit.record("new-tools"  kit.record("new-clickable"  kit.record("new-chart"
//   kit.record("new-side-chat"  kit.record("new-reset"
import QtQuick

VideoChapter {
    id: chapter

    VideoTools { id: tools; tour: chapter.tour; kit: chapter.kit; app: chapter.app; body: chapter.body; grabItem: chapter.grabItem }

    function featuresPage(next) {
        openPage("ConfigFeatures.qml", null, function(page) {
            kit.later(1000, function() {
                kit.record("new-features", scratch, 80, function(done) {
                    kit.later(2500, function() { scrollThrough(page, 16000, 100000, function() { kit.later(1500, done); }); });
                }, function() { closePage(page, next); });
            });
        });
    }

    // The newest message of the open chat with this role, as an index.
    function lastIndex(role) {
        for (var i = app.messages.length - 1; i >= 0; i--)
            if (app.messages[i].role === role) return i;
        return -1;
    }

    function readFile(next) {
        config.agentToolsEnabled = true;
        config.agentToolsWrite = true;
        tools.flow("new-tools", function(done) {
            kit.later(1200, function() {
                tools.ask("Read docs/voice.md and save a short summary as voice-summary.md.", function() {
                    kit.waitFor("the permission card", function() {
                        var allow = kit.find(tour.target, "allowButton");
                        return allow !== null && allow.visible;
                    }, 20000, function() {
                        kit.later(2500, function() {
                            var allow = kit.find(tour.target, "allowButton");
                            tap(allow, null, function() {
                                allow.clicked();
                                tools.waitAnswer(function() {
                                    // Open the steps box: the read and the write, each with what it did.
                                    var steps = kit.find(tour.target, "activitySummary");
                                    if (!steps) { kit.later(2500, done); return; }
                                    tap(steps, null, function() {
                                        if (steps.clicked) steps.clicked(); else if (steps.toggle) steps.toggle();
                                        kit.later(4000, done);
                                    });
                                }, 1500);
                            });
                        });
                    });
                });
            });
        }, next);
    }

    // Buttons under the plan; then, in the same chat, a side chat about the reply one of them brought.
    function clickable(next) {
        config.clickableAnswersEnabled = true;
        config.sideChatsEnabled = true;
        tools.fresh(function() {
            app.chatInputText = "";
            kit.record("new-clickable", grabItem, 80, function(done) {
                kit.later(1200, function() {
                    tools.ask("Plan a relaxed weekend in Lisbon for me.", function() {
                        kit.waitFor("the buttons", function() {
                            var b = kit.find(tour.target, "choiceButton");
                            return b !== null && b.visible && !app.loading;
                        }, 30000, function() {
                            tools.scroll(100000, 40, 40, function() {
                                kit.later(2200, function() {
                                    var first = kit.find(tour.target, "choiceButton");
                                    tap(first, null, function() {
                                        first.clicked();
                                        tools.waitAnswer(function() { kit.later(1500, done); }, 2000);
                                    });
                                });
                            });
                        });
                    });
                });
            }, function() { chapter.sideChat(function() { tools.tidy(next); }); });
        });
    }

    // Recorded on its own (the frames go on in the same chat): a side question about the last reply.
    function sideChat(then) {
        kit.record("new-side-chat", grabItem, 80, function(done) {
            var i = chapter.lastIndex("assistant");
            tools.press(i, "Side chat", function() {
                kit.waitFor("the side chat", function() { var p = kit.find(tour.target, "sideChatPanel"); return p !== null && p.visible; }, 8000, function() {
                    var input = kit.find(tour.target, "sideInput");
                    kit.later(900, function() {
                        typeInto(input, "What is a pastel de nata?", 45, function() {
                            var send = kit.find(tour.target, "sideSendButton");
                            kit.later(500, function() {
                                tap(send, null, function() {
                                    send.clicked();
                                    kit.later(5000, function() {
                                        var back = kit.find(tour.target, "sideBackButton");
                                        tap(back, null, function() {
                                            back.clicked();
                                            kit.later(1500, done);
                                        });
                                    });
                                });
                            });
                        });
                    });
                });
            }, 900);
        }, then);
    }

    function chart(next) {
        tools.flow("new-chart", function(done) {
            kit.later(1200, function() {
                tools.ask("Make a chart of my spending by month.", function() {
                    tools.waitAnswer(function() { tools.scroll(100000, 40, 40, function() { kit.later(3500, done); }); }, 1500);
                });
            });
        }, next);
    }

    function resetPage(next) {
        openPage("ConfigAppearance.qml", null, function(page) {
            kit.later(1000, function() {
                kit.record("new-reset", scratch, 80, function(done) {
                    var check = byName(page, "workspaceBarCheck");
                    kit.later(1500, function() {
                        tap(check, scratch, function() {
                            check.toggle();
                            check.toggled();
                            kit.later(1200, function() {
                                scrollThrough(page, 5000, 100000, function() {
                                    var button = byName(page.footer, "resetPageButton");
                                    tap(button, scratch, function() {
                                        button.clicked();
                                        kit.later(2200, function() {
                                            var confirm = byName(page.footer, "resetPageConfirm");
                                            tap(confirm, scratch, function() {
                                                confirm.clicked();
                                                kit.later(3000, done);
                                            });
                                        });
                                    });
                                });
                            });
                        });
                    });
                }, function() { closePage(page, next); });
            });
        });
    }

    function run(next) { seq([featuresPage, readFile, clickable, chart, resetPage], next); }
}
