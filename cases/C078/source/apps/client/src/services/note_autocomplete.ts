                        const actionClass = suggestion.action === "search-notes" ? "search-notes-action" : "";

                        // Choose appropriate icon based on action
                        let iconClass = suggestion.icon ?? "bx bx-note";
                        if (suggestion.action === "search-notes") {
                            iconClass = "bx bx-search";
                        } else if (suggestion.action === "create-note") {
                            iconClass = "bx bx-plus";
                        } else if (suggestion.action === "external-link") {
                            iconClass = "bx bx-link-external";
                        }

                        // Simplified HTML structure without nested divs
                        let html = `<div class="note-suggestion ${actionClass}">`;
                        html += `<span class="icon ${iconClass}"></span>`;
                        html += `<span class="text">`;
                        html += `<span class="search-result-title">${suggestion.highlightedNotePathTitle}</span>`;
