namespace Sokiable.Core.Tests;

/// The "Explain" sandbox: the selected text comes from web pages, so these flags are a security boundary.
public class ExplainerTests
{
    private const string OutFile = "out.txt";

    [Fact]
    public void Codex_ignores_user_config_and_rules_and_stays_read_only()
    {
        var args = Explainer.Arguments(Agent.Codex, OutFile);
        Assert.Contains("--ignore-user-config", args);
        Assert.Contains("--ignore-rules", args);
        Assert.Contains("--ephemeral", args);
        Assert.Equal("read-only", args[Array.IndexOf(args, "--sandbox") + 1]);
        Assert.Equal("-", args[^1]); // prompt is read from stdin
    }

    [Fact]
    public void Claude_runs_without_tools_mcp_or_settings()
    {
        var args = Explainer.Arguments(Agent.Claude, OutFile);
        Assert.Equal("", args[Array.IndexOf(args, "--tools") + 1]);
        Assert.Equal("", args[Array.IndexOf(args, "--setting-sources") + 1]);
        Assert.Contains("--strict-mcp-config", args);
        Assert.Contains("--no-session-persistence", args);
    }

    [Theory]
    [InlineData(Agent.Claude)]
    [InlineData(Agent.Codex)]
    public void Prompt_never_reaches_the_arguments(Agent agent)
    {
        var args = Explainer.Arguments(agent, OutFile);
        // Every argument is a short fixed flag or the generated out-file path: no prose, no line breaks.
        Assert.All(args, a => Assert.DoesNotContain('\n', a));
        Assert.DoesNotContain(args, a => a.Contains("English", StringComparison.Ordinal));
        Assert.DoesNotContain(args, a => Explainer.SystemPrompt("uk").Contains(a, StringComparison.Ordinal) && a.Length > 12);
    }

    [Fact]
    public void Copilot_is_not_run_through_arguments()
    {
        Assert.Throws<InvalidOperationException>(() => Explainer.Arguments(Agent.Copilot, OutFile));
    }
}
