/// SCO issue analysis for the plan's decisions (the PLAN- Issues raised by TwelveDays.Plan.Decisions,
/// whose processName names this process). SCO's Run Issue Analysis job starts it for each analysis run.
/// <ol>
/// <li>Works on the analysis record SCO created for this run (request.issueAnalysisId).</li>
/// <li>Writes the root cause, the impact, the recommendation and the options, priced, into SCO's
/// IssueAnalysis and ActionScenarios (<class>TwelveDays.Plan.Options</class>).</li>
/// <li>Nothing left to decide: saves the analysis and ends.</li>
/// <li>Otherwise hands the Issue to the workflow (saveWorkflowAnalysisToIssue) and asks Sam through the
/// Interoperability Workflow operation "Twelve Days Planner". The answer comes from the Decisions
/// page, which calls SCO's completeissueworkflow API, or from the Workflow inbox.</li>
/// <li>Carries out the option picked (dates on sales orders, shipments or purchase orders changed
/// through SCO's Data API, each change recorded) and reports the result to SCO, which closes the
/// Issue. Then plans again, in the background, so every page shows the plan as it now stands.</li>
/// <li>A task that ends with "Cancelled" was replaced by a newer analysis of the Issue (SCO cancels
/// the old task when the analysis is run again): that run ends without touching the Issue.</li>
/// </ol>
Class TwelveDays.BP.DecisionAnalysis Extends Ens.BusinessProcessBPL [ DependsOn = TwelveDays.Plan.Options ]
{

/// The Workflow operation (and role) that stands for Sam, the planner.
Parameter PLANNER = "Twelve Days Planner";

XData BPL [ XMLNamespace = "http://www.intersystems.com/bpl" ]
{
<process language='objectscript' request='SC.Core.BP.Message.IssueAnalysisRequest' response='Ens.Response' contextsuperclass='SC.Core.BP.IssueContext' height='1300' width='1000'>
<context>
<property name='case' type='%String' instantiate='0'>
<parameters>
<parameter name='MAXLEN' value=''/>
</parameters>
</property>
<property name='toDecide' type='%Boolean' instantiate='0'/>
<property name='taskSubject' type='%String' instantiate='0'>
<parameters>
<parameter name='MAXLEN' value='255'/>
</parameters>
</property>
<property name='taskMessage' type='%String' instantiate='0'>
<parameters>
<parameter name='MAXLEN' value='2000'/>
</parameters>
</property>
<property name='taskActions' type='%String' instantiate='0'>
<parameters>
<parameter name='MAXLEN' value='255'/>
</parameters>
</property>
<property name='decision' type='%String' instantiate='0'/>
<property name='decidedBy' type='%String' instantiate='0'>
<parameters>
<parameter name='MAXLEN' value='128'/>
</parameters>
</property>
<property name='outcome' type='%String' instantiate='0'>
<parameters>
<parameter name='MAXLEN' value='2000'/>
</parameters>
</property>
</context>
<sequence xend='200' yend='1200'>
<assign name='Load the Issue' property='context.issueId' value='request.issueId' action='set' xpos='200' ypos='250'/>
<code name='Use the analysis record of this run' xpos='200' ypos='350'>
<![CDATA[ set existing = ##class(SC.Core.Data.Internal.IssueAnalysis).%OpenId(request.issueAnalysisId)
 if $isobject(existing) set context.analysis = existing]]>
</code>
<assign name='Name the process' property='context.analysis.processName' value='request.targetProcess' action='set' xpos='200' ypos='450'/>
<code name='Price the options' xpos='200' ypos='550'>
<annotation>Root cause, impact and options from the latest packing plan.</annotation>
<![CDATA[ $$$LOGINFO("Issue "_request.issueId_", analysis "_request.issueAnalysisId)
 set context.toDecide = ##class(TwelveDays.Plan.Options).Fill(context, .case)
 set context.case = case.%ToJSON()
 if context.toDecide {
   set context.taskSubject = $extract(case.task.subject, 1, 255)
   set context.taskMessage = $extract(case.task.message, 1, 2000)
   set context.taskActions = case.task.actions
 }]]>
</code>
<if name='Anything to decide?' condition='context.toDecide' xpos='200' ypos='650' xend='200' yend='1100'>
<false>
<code name='Save the analysis' xpos='335' ypos='800'>
<![CDATA[ set status = context.saveAnalysisToIssue()]]>
</code>
</false>
<true>
<code name='Hand over to the workflow' xpos='65' ypos='800'>
<![CDATA[ set status = context.saveWorkflowAnalysisToIssue()]]>
</code>
<call name='Ask Sam' target='Twelve Days Planner' async='1' xpos='65' ypos='900'>
<request type='EnsLib.Workflow.TaskRequest'>
<assign property='callrequest.%Subject' value='context.taskSubject' action='set'/>
<assign property='callrequest.%Message' value='context.taskMessage' action='set'/>
<assign property='callrequest.%Actions' value='context.taskActions' action='set'/>
<assign property='callrequest.%Priority' value='context.analysis.urgency' action='set'/>
</request>
<response type='EnsLib.Workflow.TaskResponse'>
<assign property='context.decision' value='callresponse.%Action' action='set'/>
<assign property='context.decidedBy' value='callresponse.%UserName' action='set'/>
</response>
</call>
<sync name='Wait for the answer' calls='Ask Sam' type='all' xpos='65' ypos='1000'/>
<code name='Carry out the decision' xpos='65' ypos='1100'>
<annotation>Write the agreed dates to SCO, tell SCO the action succeeded (it closes the Issue), plan again.</annotation>
<![CDATA[ // A newer analysis of the same Issue cancels this run's task: SCO answers it with "Cancelled". The
 // newer run owns the Issue now, so this one ends without touching it.
 if '$listfind($listfromstring(context.taskActions), context.decision) {
   $$$LOGINFO(request.issueId_": task ended with "_$select(context.decision = "": "no answer", 1: """"_context.decision_"""")_" (replaced by a newer analysis); nothing done")
   quit
 }
 set ok = 1
 try {
   set issue = ##class(SC.Data.Issue).%OpenId(request.issueId)
   set note = $select($isobject(issue): issue.resolutionNote, 1: "")
   set context.outcome = ##class(TwelveDays.Plan.Options).Apply($select($isobject(issue): issue.uid, 1: request.issueId), context.decision, context.decidedBy, note, context.case)
 } catch ex {
   set ok = 0, context.outcome = "Failed: "_ex.DisplayString()
 }
 do ##class(SC.Core.Util.IssueUtil).WorkflowActionStatus(request.issueId, ok)
 if ok {
   do ##class(TwelveDays.Plan.Options).KeepNote(request.issueId)
   // In its own process, so the next decision's analysis does not wait for the plan.
   job ##class(TwelveDays.Plan.Packing).ReplanAfterDecision()
 }
 $$$LOGINFO(request.issueId_": "_context.outcome)]]>
</code>
</true>
</if>
</sequence>
</process>
}

}
