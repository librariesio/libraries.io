# frozen_string_literal: true

require "rails_helper"

describe "repository routes with dots in the owner", type: :routing do
  it "routes web repository pages" do
    expect(get: "/gitlab/foo.bar/baz").to route_to(controller: "repositories", action: "show", host_type: "gitlab", owner: "foo.bar", name: "baz", format: "html")
    expect(get: "/gitlab/foo.bar/baz/tags").to route_to(controller: "repositories", action: "tags", host_type: "gitlab", owner: "foo.bar", name: "baz")
  end

  it "routes API repository endpoints" do
    expect(get: "/api/gitlab/foo.bar/baz").to route_to(controller: "api/repositories", action: "show", host_type: "gitlab", owner: "foo.bar", name: "baz", format: :json)
    expect(get: "/api/gitlab/foo.bar/baz/dependencies").to route_to(controller: "api/repositories", action: "dependencies", host_type: "gitlab", owner: "foo.bar", name: "baz", format: :json)
  end
end
