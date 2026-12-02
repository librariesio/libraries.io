# frozen_string_literal: true

require "rails_helper"

describe "Api::ProjectsController" do
  let!(:user) { create(:user) }
  let!(:project) { create(:project, name: "foo.bar@baz:bah,name") }
  let!(:dependent_project) { create(:project) }
  let!(:version) { create(:version, project: project, repository_sources: ["Rubygems"]) }
  let!(:dependent_version) { create(:version, project: dependent_project) }
  let!(:dependency) { create(:dependency, version: version, project: dependent_project) }
  let!(:internal_user) { create(:user) }

  let!(:project_with_unknown_deps) { create(:project, name: "a-freshly-ingested-project") }
  let!(:version_with_unknown_deps) { create(:version, project: project_with_unknown_deps, repository_sources: ["Rubygems"], updated_at: 2.days.ago) }

  before :each do
    internal_user.current_api_key.update_attribute(:is_internal, true)
    project.reload
    dependent_project.reload
    project_with_unknown_deps.reload
    version.set_dependencies_count
  end

  describe "GET /api/:platform/:name", type: :request do
    it "renders successfully" do
      get "/api/#{project.platform}/#{project.name}?api_key=#{user.api_key}"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql project_json_response(project).to_json
    end

    it "returns unauthorized without an api key" do
      get "/api/#{project.platform}/#{project.name}"
      expect(response).to have_http_status(:unauthorized)
    end

    it "renders successfully with internal API key" do
      get "/api/#{project.platform}/#{project.name}?api_key=#{internal_user.api_key}"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")

      # with internal API key we add updated_at field
      expected_response = project_json_response(project)
      expected_response[:updated_at] = project.updated_at.iso8601(3)
      expect(response.body).to be_json_eql expected_response.to_json
    end

    it "does not query versions on a cache hit" do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)

      # warm the cache
      get "/api/#{project.platform}/#{project.name}?api_key=#{user.api_key}"
      expect(response).to have_http_status(:success)

      queries = []
      subscriber = ->(_, _, _, _, values) { queries << values[:sql] }
      ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") do
        get "/api/#{project.platform}/#{project.name}?api_key=#{user.api_key}"
      end

      expect(response).to have_http_status(:success)
      expect(queries.grep(/from\s+"?versions"?/i)).to be_empty
    end
  end

  # Disabled for performance reasons
  xdescribe "GET /api/:platform/:name/dependents", type: :request do
    it "renders successfully" do
      get "/api/#{dependent_project.platform}/#{dependent_project.name}/dependents"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql [project_json_response(project)].to_json
    end

    it "renders name only" do
      get "/api/#{dependent_project.platform}/#{dependent_project.name}/dependents?subset=name_only"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql [{ name: project.name }].to_json
    end
  end

  describe "GET /api/:platform/:name/dependent_repositories", type: :request do
    it "renders successfully with an api key" do
      get "/api/#{project.platform}/#{project.name}/dependent_repositories?api_key=#{user.api_key}"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql []
    end

    it "returns unauthorized without an api key" do
      get "/api/#{project.platform}/#{project.name}/dependent_repositories"
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "GET /api/projects/updated", type: :request do
    it "renders successfully" do
      get "/api/projects/updated?start_time=#{1.year.ago.utc.iso8601}&api_key=#{internal_user.api_key}"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql ({
        updated: [
          {
            platform: project.platform,
            name: project.name,
            updated_at: project.updated_at.utc.iso8601(3),
          },
          {
            platform: dependent_project.platform,
            name: dependent_project.name,
            updated_at: dependent_project.updated_at.utc.iso8601(3),
          },
          {
            platform: project_with_unknown_deps.platform,
            name: project_with_unknown_deps.name,
            updated_at: project_with_unknown_deps.updated_at.utc.iso8601(3),
          },
        ],
        deleted: [],
      }).to_json
    end

    it "ignores stuff after end_time" do
      get "/api/projects/updated?start_time=#{1.year.ago.utc.iso8601}&end_time=#{1.month.ago.utc.iso8601}&api_key=#{internal_user.api_key}"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql ({
        updated: [],
        deleted: [],
      }).to_json
    end

    it "ignores stuff before start_time" do
      after_everything = [project.updated_at, dependent_project.updated_at, project_with_unknown_deps.updated_at].max + 1
      get "/api/projects/updated?start_time=#{after_everything.utc.iso8601}&api_key=#{internal_user.api_key}"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql ({
        updated: [],
        deleted: [],
      }).to_json
    end

    it "errors if no start_time" do
      expect { get "/api/projects/updated?api_key=#{internal_user.api_key}" }
        .to raise_exception(ActionController::ParameterMissing)
    end

    it "errors if api_key is not internal" do
      expect { get "/api/projects/updated?api_key=#{user.api_key}" }
        .to raise_exception(ActionController::BadRequest)
    end

    it "errors if start_time is garbage" do
      expect { get "/api/projects/updated?start_time=NOTADATE&api_key=#{internal_user.api_key}" }
        .to raise_exception(ArgumentError)
    end

    it "errors if end_time is garbage" do
      expect { get "/api/projects/updated?start_time=#{1.year.ago.utc.iso8601}&end_time=NOTADATE&api_key=#{internal_user.api_key}" }
        .to raise_exception(ArgumentError)
    end

    it "notices deletions" do
      deleted_digest = DeletedProject.digest_from_platform_and_name(project.platform, project.name)
      project.destroy!
      get "/api/projects/updated?start_time=#{1.year.ago.utc.iso8601}&api_key=#{internal_user.api_key}"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql ({
        updated: [
          {
            platform: dependent_project.platform,
            name: dependent_project.name,
            updated_at: dependent_project.updated_at.utc.iso8601(3),
          },
          {
            platform: project_with_unknown_deps.platform,
            name: project_with_unknown_deps.name,
            updated_at: project_with_unknown_deps.updated_at.utc.iso8601(3),
          },
        ],
        deleted: [
          {
            digest: deleted_digest,
            updated_at: DeletedProject.first.updated_at.utc.iso8601(3),
          },
        ],
      }).to_json
    end
  end

  describe "GET /api/:platform/:name/:number/dependencies", type: :request do
    it "renders successfully" do
      get "/api/#{project.platform}/#{project.name}/#{version.number}/dependencies?api_key=#{user.api_key}"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql(
        {
          code_of_conduct_url: project.code_of_conduct_url,
          contributions_count: 0,
          contribution_guidelines_url: project.contribution_guidelines_url,
          dependencies_for_version: version.number,
          dependent_repos_count: project.dependent_repos_count,
          dependents_count: project.dependents_count,
          deprecation_reason: project.deprecation_reason,
          dependencies: version.dependencies.map do |dependency|
            {
              project_name: dependency.name,
              name: dependency.name,
              platform: dependency.platform,
              requirements: dependency.requirements,
              latest_stable: dependency.latest_stable,
              latest: dependency.latest,
              deprecated: dependency.deprecated,
              outdated: dependency.outdated,
              filepath: dependency.filepath,
              kind: dependency.kind,
              optional: dependency.optional,
              normalized_licenses: dependency.project.normalized_licenses,
            }
          end,
          description: project.description,
          forks: project.forks,
          funding_urls: project.funding_urls,
          homepage: project.homepage,
          keywords: project.keywords,
          language: project.language,
          latest_download_url: project.latest_download_url,
          latest_release_number: project.latest_release_number,
          latest_release_published_at: project.latest_release_published_at,
          latest_stable_release_number: project.latest_stable_release_number,
          latest_stable_release_published_at: project.latest_stable_release_published_at,
          license_normalized: project.license_normalized,
          licenses: project.licenses,
          name: project.name,
          normalized_licenses: project.normalized_licenses,
          package_manager_url: project.package_manager_url,
          platform: project.platform,
          rank: project.rank,
          repository_license: project.repository_license,
          repository_status: project.repository_status,
          repository_url: project.repository_url,
          security_policy_url: project.security_policy_url,
          stars: project.stars,
          status: project.status,
          versions: project.versions.as_json(only: %i[number original_license published_at spdx_expression researched_at repository_sources]),
        }.to_json
      )
    end

    context "with a long version" do
      let!(:version) { create(:version, number: "1.0.0-alpha-a.b-c-somethinglong+build.1-aef.1-its-okay", project: project, repository_sources: ["Rubygems"]) }

      it "renders successfully" do
        get "/api/#{project.platform}/#{project.name}/#{version.number}/dependencies?api_key=#{user.api_key}"
        expect(response).to have_http_status(:success)
        expect(response.content_type).to start_with("application/json")
        expect(response.body).to be_json_eql(
          {
            code_of_conduct_url: project.code_of_conduct_url,
            contributions_count: 0,
            contribution_guidelines_url: project.contribution_guidelines_url,
            dependencies_for_version: version.number,
            dependent_repos_count: project.dependent_repos_count,
            dependents_count: project.dependents_count,
            deprecation_reason: project.deprecation_reason,
            dependencies: version.dependencies.map do |dependency|
              {
                project_name: dependency.name,
                name: dependency.name,
                platform: dependency.platform,
                requirements: dependency.requirements,
                latest_stable: dependency.latest_stable,
                latest: dependency.latest,
                deprecated: dependency.deprecated,
                outdated: dependency.outdated,
                filepath: dependency.filepath,
                kind: dependency.kind,
                optional: dependency.optional,
                normalized_licenses: dependency.project.normalized_licenses,
              }
            end,
            description: project.description,
            forks: project.forks,
            funding_urls: project.funding_urls,
            homepage: project.homepage,
            keywords: project.keywords,
            language: project.language,
            latest_download_url: project.latest_download_url,
            latest_release_number: project.latest_release_number,
            latest_release_published_at: project.latest_release_published_at,
            latest_stable_release_number: project.latest_stable_release_number,
            latest_stable_release_published_at: project.latest_stable_release_published_at,
            license_normalized: project.license_normalized,
            licenses: project.licenses,
            name: project.name,
            normalized_licenses: project.normalized_licenses,
            package_manager_url: project.package_manager_url,
            platform: project.platform,
            rank: project.rank,
            repository_license: project.repository_license,
            repository_status: project.repository_status,
            repository_url: project.repository_url,
            security_policy_url: project.security_policy_url,
            stars: project.stars,
            status: project.status,
            versions: project.versions.as_json(only: %i[number original_license published_at spdx_expression researched_at repository_sources]),
          }.to_json
        )
      end
    end
  end

  describe "GET /api/:platform/:name/dependencies?subset=minimum", type: :request do
    it "renders successfully" do
      get "/api/#{project.platform}/#{project.name}/#{version.number}/dependencies?subset=minimum&api_key=#{user.api_key}"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql({
        "name": project.name,
        "platform": project.platform,
        "dependencies_for_version": version.number,
        "dependencies": version.dependencies.map do |dependency|
          {
            "project_name": dependency.name,
            "name": dependency.name,
            "platform": dependency.platform,
            "requirements": dependency.requirements,
            "latest_stable": dependency.latest_stable,
            "latest": dependency.latest,
            "deprecated": dependency.deprecated,
            "outdated": dependency.outdated,
            "filepath": dependency.filepath,
            "kind": dependency.kind,
            "optional": dependency.optional,
            "normalized_licenses": dependency.project.normalized_licenses,
          }
        end,
      }.to_json)
    end
  end

  describe "POST /api/projects/dependencies", type: :request do
    before do
      allow(PackageManagerDownloadWorker).to receive(:perform_async)
    end

    it "renders successfully" do
      post "/api/projects/dependencies", params: {
        api_key: user.api_key,
        subset: "minimum",
        projects: [
               { name: project.name,
                 platform: project.platform,
                 version: version.number },
               # supposed to lowercase name/platform when needed,
               # and omit version to use latest
               { name: project.name.upcase,
                 platform: project.platform.upcase },
               # 404 on platform
               { name: "nope",
                 platform: "unplatform" },
               # 404 on name
               { name: "noooooo",
                 platform: "rubygems" },
               # deps haven't been saved yet
               { name: project_with_unknown_deps.name,
                 platform: project_with_unknown_deps.platform },

        ],
      }
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql([
        { status: 200,
          body: {
            "name": project.name,
            "platform": project.platform,
            "dependencies_for_version": version.number,
            "dependencies": version.dependencies.map do |dependency|
              {
                "project_name": dependency.name,
                "name": dependency.name,
                "platform": dependency.platform,
                "requirements": dependency.requirements,
                "latest_stable": dependency.latest_stable,
                "latest": dependency.latest,
                "deprecated": dependency.deprecated,
                "outdated": dependency.outdated,
                "filepath": dependency.filepath,
                "kind": dependency.kind,
                "optional": dependency.optional,
                "normalized_licenses": dependency.project.normalized_licenses,
              }
            end,
          } },
        { status: 200,
          body: {
            "name": project.name,
            "platform": project.platform,
            "dependencies_for_version": version.number,
            "dependencies": version.dependencies.map do |dependency|
              {
                "project_name": dependency.name,
                "name": dependency.name,
                "platform": dependency.platform,
                "requirements": dependency.requirements,
                "latest_stable": dependency.latest_stable,
                "latest": dependency.latest,
                "deprecated": dependency.deprecated,
                "outdated": dependency.outdated,
                "filepath": dependency.filepath,
                "kind": dependency.kind,
                "optional": dependency.optional,
                "normalized_licenses": dependency.project.normalized_licenses,
              }
            end,
          } },
        { status: 404,
          body: {
            "error": "Error 404, project or project version not found.",
            "name": "nope",
            "platform": "unplatform",
            "dependencies_for_version": "latest",
          } },
        { status: 404,
          body: {
            "error": "Error 404, project or project version not found.",
            "name": "noooooo",
            "platform": "rubygems",
            "dependencies_for_version": "latest",
          } },
        { status: 200,
          body: {
            "name": project_with_unknown_deps.name,
            "platform": project_with_unknown_deps.platform,
            "dependencies_for_version": version_with_unknown_deps.number,
            "dependencies": nil,
          } },
        ].to_json)

      expect(version_with_unknown_deps.reload.updated_at).to be_within(1.second).of(Time.current)
      expect(PackageManagerDownloadWorker).to have_received(:perform_async).with(
        "Rubygems",
        project_with_unknown_deps.name,
        version_with_unknown_deps.number,
        "Api::Projects#dependencies_bulk"
      )
    end
  end

  describe "GET /api/:platform/:name/contributors", type: :request do
    it "renders successfully" do
      get "/api/#{project.platform}/#{project.name}/contributors?api_key=#{user.api_key}"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql([].to_json)
    end

    context "for a Pypi project that has an un-normalized name" do
      let!(:project) { create(:project, platform: "Pypi", name: "this_IS__NOT__a-normalized-NAME") }

      context "that redirects to the name of the project" do
        it "redirects" do
          get "/api/pypi/this-is-NOT...a-normalized-name/contributors?api_key=#{user.api_key}"
          expect(response).to redirect_to("/api/pypi/this_IS__NOT__a-normalized-NAME/contributors?api_key=#{user.api_key}")
        end
      end

      context "that is not found" do
        it "returns not found" do
          expect { get "/api/pypi/unknown%2Fproject/contributors?api_key=#{user.api_key}" }
            .to raise_exception(ActiveRecord::RecordNotFound)
        end
      end
    end
  end

  describe "GET /api/:platform/:name/sourcerank", type: :request do
    it "renders successfully" do
      get "/api/#{project.platform}/#{project.name}/sourcerank?api_key=#{user.api_key}"
      expect(response).to have_http_status(:success)
      expect(response.content_type).to start_with("application/json")
      expect(response.body).to be_json_eql({
        "all_prereleases": 0,
        "any_outdated_dependencies": 0,
        "basic_info_present": 1,
        "contributors": 0,
        "dependent_projects": 0,
        "dependent_repositories": 0,
        "follows_semver": 1,
        "is_deprecated": 0,
        "is_removed": 0,
        "is_unmaintained": 0,
        "license_present": 1,
        "not_brand_new": 0,
        "one_point_oh": 1,
        "readme_present": 0,
        "recent_release": 1,
        "repository_present": 0,
        "stars": 0,
        "subscribers": 0,
        "versions_present": 0,
      }.to_json)
    end
  end

  describe "GET /api/:platform/:name/sync", type: :request do
    context "without internal api key" do
      it "forbids action" do
        get "/api/#{project.platform}/#{project.name}/sync", params: { api_key: user.api_key }

        expect(response).to have_http_status(:forbidden)
        expect(response.content_type).to start_with("application/json")
        expect(response.body).to include("403")
      end
    end

    context "already recently synced" do
      before { project.update!(last_synced_at: 1.hour.ago) }

      it "notifies already recently synced" do
        get "/api/#{project.platform}/#{project.name}/sync", params: { api_key: internal_user.api_key }

        expect(response).to have_http_status(:success)
        expect(response.content_type).to start_with("application/json")
        expect(response.body).to include("Project has already been synced recently")
      end
    end

    context "success" do
      it "notifies the sync is queued" do
        expect_any_instance_of(Project).to receive(:manual_sync).with(force_sync_dependencies: false)

        get "/api/#{project.platform}/#{project.name}/sync", params: { api_key: internal_user.api_key }

        expect(response).to have_http_status(:success)
        expect(response.content_type).to start_with("application/json")
        expect(response.body).to include("Project queued for re-sync")
      end

      it "notifies the sync is queued with force_sync_dependencies=true" do
        expect_any_instance_of(Project).to receive(:manual_sync).with(force_sync_dependencies: true)

        get "/api/#{project.platform}/#{project.name}/sync", params: { api_key: internal_user.api_key, force_sync_dependencies: true }

        expect(response).to have_http_status(:success)
        expect(response.content_type).to start_with("application/json")
        expect(response.body).to include("Project queued for re-sync")
      end
    end
  end
end
