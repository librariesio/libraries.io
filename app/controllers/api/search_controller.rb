# frozen_string_literal: true

class Api::SearchController < Api::ApplicationController
  before_action :require_api_key

  def index
    include_versions = params.fetch(:include_versions, "true") == "true"

    @projects = search_projects(params[:q]).strict_loading.includes(:repository)
    @projects = @projects.includes(:versions) if include_versions
    @projects = @projects.paginate(page: page_number, per_page: per_page_number)

    render json: @projects, each_serializer: ProjectSerializer, include_versions: include_versions
  end

  private

  def allowed_sorts
    %w[rank stars dependents_count dependent_repos_count latest_release_published_at created_at contributions_count]
  end
end
