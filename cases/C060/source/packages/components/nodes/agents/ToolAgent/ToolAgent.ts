class ToolAgent_Agents implements INode {

    constructor(fields?: { sessionId?: string }) {
        this.label = 'Tool Agent'
        this.name = 'toolAgent'

    }

}

module.exports = { nodeClass: ToolAgent_Agents }
