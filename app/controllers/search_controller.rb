# frozen_string_literal: true

class SearchController < ApplicationController
  before_action :ensure_logged_in

  def index
    @query = params[:q]
    @title = page_title

    @any_criteria = params
      .values_at(:q, :platforms, :languages, :licenses, :keywords)
      .any?(&:present?)

    @projects = if @any_criteria
                  search_projects(@query).paginate(page: params[:page])
                else
                  Project.none.paginate(page: params[:page])
                end

    respond_to do |format|
      format.html
      format.atom
    end
  end

  private

  helper_method :search_params
  def search_params
    params.permit(:q, :sort, :platforms, :languages, :licenses, :keywords)
  end

  def allowed_sorts
    %w[rank stars dependents_count dependent_repos_count latest_release_published_at created_at contributions_count]
  end

  def page_title
    return "Search for #{params[:q]}" if params[:q].present?

    modifiers = []
    modifiers << current_licenses if current_licenses.present?
    modifiers << current_platforms if current_platforms.present?
    modifiers << current_languages if current_languages.present?
    modifiers << current_keywords if current_keywords.present?

    modifier = " #{modifiers.compact.join(' ')} "

    case params[:sort]
    when "created_at"
      "New#{modifier}Projects"
    when "updated_at"
      "Updated#{modifier}Projects"
    when "latest_release_published_at"
      "Updated#{modifier}Projects"
    else
      "Popular#{modifier}Projects"
    end
  end
end
