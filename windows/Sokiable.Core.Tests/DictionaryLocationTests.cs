namespace Sokiable.Core.Tests;

public class DictionaryLocationTests
{
    private static readonly string User = Path.Combine("u", "Sokiable");
    private static readonly string App = Path.Combine("apps", "Sokiable");

    [Fact]
    public void User_copy_wins()
    {
        Assert.Equal(Path.Combine(User, "dict.sqlite"), DictionaryLocation.Resolve(User, App, _ => true));
    }

    [Fact]
    public void Falls_back_to_the_copy_next_to_the_exe()
    {
        var bundled = Path.Combine(App, "dict.sqlite");
        Assert.Equal(bundled, DictionaryLocation.Resolve(User, App, p => p == bundled));
    }

    [Fact]
    public void None_found_points_at_the_user_folder()
    {
        Assert.Equal(Path.Combine(User, "dict.sqlite"), DictionaryLocation.Resolve(User, null, _ => false));
    }
}
